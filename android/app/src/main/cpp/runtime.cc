// Stands in for ONNX Runtime, so that sherpa-onnx can use the GPU.
//
// sherpa-onnx reaches ONNX Runtime through OrtGetApiBase and has no setting for
// WebGPU. This library passes everything on to the real one, but can make a
// model run on the GPU, and can stop such a run halfway.
//
// sherpa-onnx ends the app if a run fails. So when the GPU is stopped or fails,
// sherpa-onnx gets a moment of silence instead, and the app asks
// hearsay_gpu_result() whether to throw it away.
#include <dlfcn.h>

#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <set>
#include <string>

#include "onnxruntime_c_api.h"

#ifdef __ANDROID__
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#endif

#ifndef HEARSAY_RUNTIME
#define HEARSAY_RUNTIME "libonnxruntime_webgpu.so"
#endif

namespace {

enum Result { kDone = 0, kStopped = 1, kFailed = 2 };

const OrtApi* real = nullptr;
std::once_flag loaded;
const OrtApiBase* real_base = nullptr;
alignas(OrtApi) unsigned char changed[sizeof(OrtApi)];

// Each voice engine has its own thread, so one engine's answers don't mix with another's.
thread_local bool use_gpu = false;
thread_local Result result = kDone;
thread_local std::string message;

std::mutex lock;  // guards everything below
std::set<const OrtSession*> gpu_sessions;
OrtRunOptions* running = nullptr;
bool stopped = false;     // the GPU may not be used now
bool terminated = false;  // the current run was told to stop

/// Notes what went wrong, and frees [status].
void Note(Result what, OrtStatus* status) {
  result = what;
  message = status ? real->GetErrorMessage(status) : "";
  if (status) real->ReleaseStatus(status);
}

OrtStatus* AddGpu(OrtSessionOptions* options) {
#ifdef HEARSAY_FAKE_GPU  // for tool/gpu_check.dart on a computer
  (void)options;
  return nullptr;
#else
  const char* keys[] = {"powerPreference", "validationMode"};
  const char* values[] = {"low-power", "disabled"};
  return real->SessionOptionsAppendExecutionProvider(options, "WebGPU", keys, values, 2);
#endif
}

OrtStatusPtr ORT_API_CALL CreateSession(const OrtEnv* env, const ORTCHAR_T* path, const OrtSessionOptions* options,
                                        OrtSession** out) noexcept {
  if (!use_gpu) return real->CreateSession(env, path, options, out);
  OrtSessionOptions* own = nullptr;
  OrtStatus* status = real->CloneSessionOptions(options, &own);
  if (!status) status = AddGpu(own);
  if (!status) status = real->CreateSession(env, path, own, out);
  if (own) real->ReleaseSessionOptions(own);
  if (!status) {
    std::lock_guard<std::mutex> guard(lock);
    gpu_sessions.insert(*out);
    return nullptr;
  }
  // The app sees that this isn't the GPU, and closes it.
  Note(kFailed, status);
  return real->CreateSession(env, path, options, out);
}

void ORT_API_CALL ReleaseSession(OrtSession* session) noexcept {
  {
    std::lock_guard<std::mutex> guard(lock);
    gpu_sessions.erase(session);
  }
  real->ReleaseSession(session);
}

OrtStatus* Silence(OrtValue** outputs, size_t count) {
  for (size_t i = 0; i < count; i++) {
    if (outputs[i]) {
      real->ReleaseValue(outputs[i]);
      outputs[i] = nullptr;
    }
  }
  OrtAllocator* allocator = nullptr;
  if (OrtStatus* status = real->GetAllocatorWithDefaultOptions(&allocator)) return status;
  const int64_t shape[] = {1, 2400};
  for (size_t i = 0; i < count; i++) {
    void* data = nullptr;
    if (OrtStatus* status = real->CreateTensorAsOrtValue(allocator, shape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
                                                         &outputs[i])) {
      return status;
    }
    if (OrtStatus* status = real->GetTensorMutableData(outputs[i], &data)) return status;
    std::memset(data, 0, 2400 * sizeof(float));
  }
  return nullptr;
}

OrtStatusPtr ORT_API_CALL Run(OrtSession* session, const OrtRunOptions* options, const char* const* input_names,
                              const OrtValue* const* inputs, size_t input_count, const char* const* output_names,
                              size_t output_count, OrtValue** outputs) noexcept {
  OrtRunOptions* own = nullptr;
  {
    std::lock_guard<std::mutex> guard(lock);
    if (gpu_sessions.count(session) > 0) {
      if (stopped) {
        Note(kStopped, nullptr);
        return Silence(outputs, output_count);
      }
      if (OrtStatus* status = real->CreateRunOptions(&own)) {
        Note(kFailed, status);
        return Silence(outputs, output_count);
      }
      running = own;
      terminated = false;
    }
  }
  if (!own) return real->Run(session, options, input_names, inputs, input_count, output_names, output_count, outputs);

  OrtStatus* status =
      real->Run(session, own, input_names, inputs, input_count, output_names, output_count, outputs);
  bool was_stopped;
  {
    std::lock_guard<std::mutex> guard(lock);
    running = nullptr;
    was_stopped = terminated;
  }
  real->ReleaseRunOptions(own);
  if (!status) return nullptr;
  Note(was_stopped ? kStopped : kFailed, status);
  return Silence(outputs, output_count);
}

const OrtApi* ORT_API_CALL GetApi(uint32_t version) noexcept {
  // sherpa-onnx asks for the version it was built with. Newer tables only add to older ones.
  if (version > ORT_API_VERSION || !real) return nullptr;
  return reinterpret_cast<const OrtApi*>(changed);
}

const char* ORT_API_CALL GetVersionString() noexcept { return real_base ? real_base->GetVersionString() : ""; }

const OrtApiBase base = {GetApi, GetVersionString};

void Load() {
  // Read by our build of ONNX Runtime: see tool/onnxruntime.
  setenv("ORT_WEBGPU_MAX_IN_FLIGHT", "2", 0);
  setenv("DAWN_VULKAN_LOW_PRIORITY", "1", 0);
  void* library = dlopen(HEARSAY_RUNTIME, RTLD_NOW | RTLD_LOCAL);
  if (!library) return;
  auto get = reinterpret_cast<const OrtApiBase* (*)()>(dlsym(library, "OrtGetApiBase"));
  if (!get) return;
  real_base = get();
  real = real_base->GetApi(ORT_API_VERSION);
  if (!real) return;
  std::memcpy(changed, real, sizeof(OrtApi));
  auto* api = reinterpret_cast<OrtApi*>(changed);
  api->CreateSession = CreateSession;
  api->ReleaseSession = ReleaseSession;
  api->Run = Run;
}

#ifdef __ANDROID__
/// Whether a GPU can keep 16-bit numbers in memory, which the model needs. It
/// asks for the same as Dawn, which otherwise fails at the first step.
bool HasHalfPrecision() {
  void* library = dlopen("libvulkan.so", RTLD_NOW | RTLD_LOCAL);
  if (!library) return false;
  auto find = reinterpret_cast<PFN_vkGetInstanceProcAddr>(dlsym(library, "vkGetInstanceProcAddr"));
  if (!find) return false;
  auto create = reinterpret_cast<PFN_vkCreateInstance>(find(nullptr, "vkCreateInstance"));
  if (!create) return false;
  VkApplicationInfo app = {};
  app.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
  app.apiVersion = VK_API_VERSION_1_1;
  VkInstanceCreateInfo info = {};
  info.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
  info.pApplicationInfo = &app;
  VkInstance instance = VK_NULL_HANDLE;
  if (create(&info, nullptr, &instance) != VK_SUCCESS) return false;
  auto destroy = reinterpret_cast<PFN_vkDestroyInstance>(find(instance, "vkDestroyInstance"));
  auto list = reinterpret_cast<PFN_vkEnumeratePhysicalDevices>(find(instance, "vkEnumeratePhysicalDevices"));
  auto about =
      reinterpret_cast<PFN_vkGetPhysicalDeviceProperties>(find(instance, "vkGetPhysicalDeviceProperties"));
  auto ask = reinterpret_cast<PFN_vkGetPhysicalDeviceFeatures2>(find(instance, "vkGetPhysicalDeviceFeatures2"));
  bool found = false;
  VkPhysicalDevice gpus[4];
  uint32_t count = 4;
  if (list && about && ask && list(instance, &count, gpus) >= 0) {
    for (uint32_t i = 0; i < count; i++) {
      VkPhysicalDeviceProperties properties;
      about(gpus[i], &properties);
      if (properties.apiVersion < VK_API_VERSION_1_1) continue;
      VkPhysicalDeviceShaderFloat16Int8Features numbers = {};
      numbers.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_FLOAT16_INT8_FEATURES;
      VkPhysicalDevice16BitStorageFeatures storage = {};
      storage.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_16BIT_STORAGE_FEATURES;
      storage.pNext = &numbers;
      VkPhysicalDeviceFeatures2 features = {};
      features.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2;
      features.pNext = &storage;
      ask(gpus[i], &features);
      // Not uniformAndStorageBuffer16BitAccess: an Adreno 830 lacks it, and works.
      found |= numbers.shaderFloat16 && features.features.shaderInt16 && storage.storageBuffer16BitAccess;
    }
  }
  if (destroy) destroy(instance, nullptr);
  return found;
}
#else
bool HasHalfPrecision() { return true; }  // tool/gpu_check.dart finds out
#endif

}  // namespace

extern "C" {

const OrtApiBase* ORT_API_CALL OrtGetApiBase() noexcept {
  std::call_once(loaded, Load);
  return &base;
}

/// Whether this phone's GPU can run the model.
int32_t hearsay_gpu_supported() {
  static const bool supported = HasHalfPrecision();
  return supported;
}

/// Whether models that this thread opens from now on run on the GPU.
void hearsay_gpu_use(int32_t on) { use_gpu = on != 0; }

/// Stops the GPU at once, or lets it run again. Works from any thread.
void hearsay_gpu_stop(int32_t stop) {
  std::lock_guard<std::mutex> guard(lock);
  stopped = stop != 0;
  if (!stopped || !running) return;
  terminated = true;
  if (OrtStatus* status = real->RunOptionsSetTerminate(running)) real->ReleaseStatus(status);
}

/// What happened on this thread since the last call: 0 all went well,
/// 1 the GPU was stopped, 2 it failed.
int32_t hearsay_gpu_result() {
  const int32_t last = result;
  result = kDone;
  return last;
}

/// Why it failed, for the last failure on this thread.
const char* hearsay_gpu_message() { return message.c_str(); }
}
