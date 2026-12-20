#include "gpu_monitor.h"

#include <pdh.h>
#include <pdhmsg.h>
#pragma warning(push, 0)
#include <d3dkmthk.h>
#pragma warning(pop)
#include <chrono>
#include <sstream>
#include <vector>

namespace {
template <typename T>
T Symbol(HMODULE lib, const char* name) {
  T fn = nullptr;
  auto proc = GetProcAddress(lib, name);
  static_assert(sizeof(fn) == sizeof(proc));
  memcpy(&fn, &proc, sizeof(fn));
  return fn;
}

// NVML is optional. Bind to the renderer by PCI address, never by ordinal.
struct Clocks {
  D3DKMT_HANDLE handle = 0;
  HMODULE lib = nullptr;
  void* device = nullptr;
  int (*shutdown)() = nullptr;
  int (*clock)(void*, unsigned, unsigned*) = nullptr;

  Clocks(LUID luid, UINT vendor) {
    D3DKMT_OPENADAPTERFROMLUID open{};
    open.AdapterLuid = luid;
    if (D3DKMTOpenAdapterFromLuid(&open) != 0) return;
    handle = open.hAdapter;
    if (vendor != 0x10de) return;
    D3DKMT_ADAPTERADDRESS pci{};
    if (!Query(KMTQAITYPE_ADAPTERADDRESS, pci)) return;
    lib = LoadLibraryExW(L"nvml.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!lib) return;
    auto init = Symbol<int (*)()>(lib, "nvmlInit_v2");
    auto done = Symbol<int (*)()>(lib, "nvmlShutdown");
    auto lookup = Symbol<int (*)(const char*, void**)>(
        lib, "nvmlDeviceGetHandleByPciBusId_v2");
    clock = Symbol<decltype(clock)>(lib, "nvmlDeviceGetClockInfo");
    if (!init || !done || !clock || !lookup || init() != 0) return;
    shutdown = done;
    char address[64]{};
    sprintf_s(address, "0000:%02x:%02x.%x", pci.BusNumber, pci.DeviceNumber,
              pci.FunctionNumber);
    if (lookup(address, &device) != 0) device = nullptr;
  }
  template <typename T>
  bool Query(KMTQUERYADAPTERINFOTYPE type, T& data) const {
    D3DKMT_QUERYADAPTERINFO req{};
    req.hAdapter = handle;
    req.Type = type;
    req.pPrivateDriverData = &data;
    req.PrivateDriverDataSize = static_cast<UINT>(sizeof(T));
    return handle && D3DKMTQueryAdapterInfo(&req) == 0;
  }
  ~Clocks() {
    if (shutdown) shutdown();
    if (lib) FreeLibrary(lib);
    if (handle) {
      D3DKMT_CLOSEADAPTER close{};
      close.hAdapter = handle;
      D3DKMTCloseAdapter(&close);
    }
  }
  void Sample(std::ostream& out) const {
    unsigned mhz = 0;
    if (device && clock(device, 0, &mhz) == 0 && mhz) {
      out << "nvml," << mhz;
    } else {
      D3DKMT_NODE_PERFDATA node{};
      if (Query(KMTQAITYPE_NODEPERFDATA, node) && node.Frequency)
        out << "wddm_node0," << static_cast<double>(node.Frequency) / 1e6;
      else
        out << "unavailable,";
    }
  }
};

struct Engines {
  PDH_HQUERY query = nullptr;
  PDH_HCOUNTER counter = nullptr;
  std::wstring prefix;
  explicit Engines(LUID luid) {
    wchar_t buffer[128]{};
    swprintf_s(buffer, L"pid_%lu_luid_0x%08x_0x%08x_phys_0_eng_",
        GetCurrentProcessId(), static_cast<unsigned>(luid.HighPart),
        static_cast<unsigned>(luid.LowPart));
    prefix = buffer;
    if (PdhOpenQueryW(nullptr, 0, &query) == ERROR_SUCCESS &&
        PdhAddEnglishCounterW(query, L"\\GPU Engine(*)\\Utilization Percentage",
                              0, &counter) == ERROR_SUCCESS) {
      PdhCollectQueryData(query);
    }
  }
  ~Engines() { if (query) PdhCloseQuery(query); }

  // One entry per engine. No other process names or values leave this function.
  std::string Read() const {
    if (!counter || PdhCollectQueryData(query) != ERROR_SUCCESS) return {};
    DWORD bytes = 0, count = 0;
    const DWORD format = PDH_FMT_DOUBLE | PDH_FMT_NOCAP100;
    if (PdhGetFormattedCounterArrayW(counter, format, &bytes, &count, nullptr)
        != PDH_MORE_DATA || !bytes) return {};
    std::vector<unsigned char> data(bytes);
    auto values = reinterpret_cast<PDH_FMT_COUNTERVALUE_ITEM_W*>(data.data());
    if (PdhGetFormattedCounterArrayW(counter, format, &bytes, &count, values)
        != ERROR_SUCCESS) return {};
    std::ostringstream result;
    for (DWORD i = 0; i < count; ++i) {
      auto& v = values[i].FmtValue;
      const wchar_t* name = values[i].szName;
      if (!name || _wcsnicmp(name, prefix.c_str(), prefix.size()) != 0 ||
          (v.CStatus != PDH_CSTATUS_VALID_DATA && v.CStatus != PDH_CSTATUS_NEW_DATA))
        continue;
      const auto suffix = name + prefix.size();
      if (!wcsstr(suffix, L"_engtype_")) continue;
      result << ',';
      for (auto p = suffix; *p; ++p) {
        result << static_cast<char>((*p >= L'a' && *p <= L'z') ||
            (*p >= L'A' && *p <= L'Z') || (*p >= L'0' && *p <= L'9') ? *p : L'_');
      }
      result << '=' << v.doubleValue;
    }
    return result.str();
  }
};
}  // namespace

void GpuMonitor::Start(LUID luid, UINT vendor) {
  Stop();
  stop_ = false;
  worker_ = std::thread([this, luid, vendor] {
    try {
      Clocks clocks(luid, vendor);
      Engines engines(luid);
      std::ostringstream rows;
      // Bound the sampler even if the Dart isolate stops responding.
      for (int i = 0; i < 160 && !stop_; ++i) {
        std::this_thread::sleep_for(std::chrono::milliseconds(500));
        if (stop_) break;
        LARGE_INTEGER qpc{};
        QueryPerformanceCounter(&qpc);
        rows << qpc.QuadPart << ',';
        clocks.Sample(rows);
        rows << engines.Read() << '\n';
      }
      data_ = rows.str();
    } catch (...) {
      data_.clear();
    }
  });
}

std::string GpuMonitor::Stop() {
  stop_ = true;
  if (worker_.joinable()) worker_.join();
  std::string result;
  result.swap(data_);
  return result;
}
