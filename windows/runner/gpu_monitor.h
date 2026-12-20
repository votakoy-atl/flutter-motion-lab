#pragma once
#include <windows.h>
#include <atomic>
#include <string>
#include <thread>

class GpuMonitor {
 public:
  ~GpuMonitor() { Stop(); }
  void Start(LUID luid, UINT vendor);
  std::string Stop();
 private:
  std::thread worker_;
  std::atomic<bool> stop_{false};
  std::string data_;
};
