#include "include/flutter_secure_storage_linux/flutter_secure_storage_linux_plugin.h"
#include "include/Secret.hpp"
#include "include/json.hpp"

#include <cstring>
#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>
#include <libsecret/secret.h>
#include <mutex>
#include <memory>
#include <sys/utsname.h>

#define flutter_secure_storage_linux_plugin(obj)                                     \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), flutter_secure_storage_linux_plugin_get_type(), \
                              FlutterSecureStorageLinuxPlugin))

struct _FlutterSecureStorageLinuxPlugin
{
  GObject parent_instance;
};

G_DEFINE_TYPE(FlutterSecureStorageLinuxPlugin, flutter_secure_storage_linux_plugin,
              g_object_get_type())

static SecretStorage keyring;
static std::mutex keyring_mutex;
void deleteIt(const gchar *key) { keyring.deleteItem(key); }
void deleteAll() { keyring.deleteKeyring(); }
void write(const gchar *key, const gchar *value)
{
  keyring.addItem(key, value);
}

FlValue *read(const gchar *key)
{
  auto str = keyring.getItem(key);
  if (str == "")
  {
    return nullptr;
  }
  return fl_value_new_string(str.c_str());
}

FlValue *readAll()
{
  FlValue *result = fl_value_new_map();
  nlohmann::json data = keyring.readFromKeyring();
  for (auto each : data.items())
  {
    fl_value_set_string_take(result, each.key().c_str(),
                             fl_value_new_string(std::string(each.value()).c_str()));
  }
  return result;
}

FlValue* containsKey(const gchar* key) {
  nlohmann::json data = keyring.readFromKeyring();
  return fl_value_new_bool(data.contains(key));
}

struct StorageTaskData {
  FlMethodCall *method_call;
  std::string method;
  std::string key;
  std::string value;
};

struct StorageTaskResult {
  FlValue *value = nullptr;
  std::string error_code;
  std::string error_message;

  ~StorageTaskResult() {
    if (value != nullptr) {
      fl_value_unref(value);
    }
  }
};

static void storage_task_data_free(gpointer user_data) {
  auto *data = static_cast<StorageTaskData *>(user_data);
  g_object_unref(data->method_call);
  delete data;
}

static void storage_task_worker(GTask *task, gpointer source_object,
                                gpointer task_data,
                                GCancellable *cancellable) {
  auto *data = static_cast<StorageTaskData *>(task_data);
  auto result = std::make_unique<StorageTaskResult>();

  try {
    std::lock_guard<std::mutex> lock(keyring_mutex);
    if (data->method == "write") {
      write(data->key.c_str(), data->value.c_str());
    } else if (data->method == "read") {
      result->value = read(data->key.c_str());
    } else if (data->method == "readAll") {
      result->value = readAll();
    } else if (data->method == "delete") {
      deleteIt(data->key.c_str());
    } else if (data->method == "deleteAll") {
      deleteAll();
    } else if (data->method == "containsKey") {
      result->value = containsKey(data->key.c_str());
    }
  } catch (const gchar *e) {
    result->error_code =
        e != nullptr && strcmp(e, "KeyringLocked") == 0
            ? "KeyringLocked"
            : "Libsecret error";
    result->error_message = e == nullptr ? "Libsecret error" : e;
  } catch (const LibsecretError &e) {
    result->error_code = e.code();
    result->error_message = e.what();
  } catch (const std::exception &e) {
    result->error_code = "StorageError";
    result->error_message = e.what();
  }

  g_task_return_pointer(
      task, result.release(),
      [](gpointer value) { delete static_cast<StorageTaskResult *>(value); });
}

static void storage_task_complete(GObject *source_object,
                                  GAsyncResult *async_result,
                                  gpointer user_data) {
  auto *task = G_TASK(async_result);
  auto *data = static_cast<StorageTaskData *>(g_task_get_task_data(task));
  std::unique_ptr<StorageTaskResult> result(
      static_cast<StorageTaskResult *>(
          g_task_propagate_pointer(task, nullptr)));

  g_autoptr(FlMethodResponse) response = nullptr;
  if (!result->error_code.empty()) {
    g_autofree gchar *safe =
        g_utf8_make_valid(result->error_message.c_str(), -1);
    g_warning("libsecret_error: %s", safe);
    response = FL_METHOD_RESPONSE(fl_method_error_response_new(
        result->error_code.c_str(), safe, nullptr));
  } else {
    response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(result->value));
  }
  fl_method_call_respond(data->method_call, response, nullptr);
}

static bool is_supported_method(const gchar *method) {
  return strcmp(method, "write") == 0 || strcmp(method, "read") == 0 ||
         strcmp(method, "readAll") == 0 || strcmp(method, "delete") == 0 ||
         strcmp(method, "deleteAll") == 0 ||
         strcmp(method, "containsKey") == 0;
}

static void respond_bad_arguments(FlMethodCall *method_call,
                                 const gchar *message) {
  g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(
      fl_method_error_response_new("Bad arguments", message, nullptr));
  fl_method_call_respond(method_call, response, nullptr);
}

static void flutter_secure_storage_linux_plugin_handle_method_call(
    FlutterSecureStorageLinuxPlugin *self, FlMethodCall *method_call) {
  const gchar *method = fl_method_call_get_name(method_call);
  FlValue *args = fl_method_call_get_args(method_call);

  if (fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    respond_bad_arguments(method_call, "args given to function is not a map");
    return;
  }
  if (!is_supported_method(method)) {
    g_autoptr(FlMethodResponse) response =
        FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }

  FlValue *key = fl_value_lookup_string(args, "key");
  FlValue *value = fl_value_lookup_string(args, "value");
  const gchar *key_string =
      key == nullptr ? nullptr : fl_value_get_string(key);
  const gchar *value_string =
      value == nullptr ? nullptr : fl_value_get_string(value);

  if (strcmp(method, "write") == 0 && (!key_string || !value_string)) {
    respond_bad_arguments(method_call, "Key or Value was null");
    return;
  }
  if ((strcmp(method, "read") == 0 || strcmp(method, "delete") == 0 ||
       strcmp(method, "containsKey") == 0) &&
      !key_string) {
    respond_bad_arguments(method_call, "Key is null");
    return;
  }

  auto *data = new StorageTaskData{
      FL_METHOD_CALL(g_object_ref(method_call)), method,
      key_string == nullptr ? "" : key_string,
      value_string == nullptr ? "" : value_string};
  GTask *task = g_task_new(G_OBJECT(self), nullptr, storage_task_complete,
                           nullptr);
  g_task_set_task_data(task, data, storage_task_data_free);
  g_task_run_in_thread(task, storage_task_worker);
  g_object_unref(task);
}

static void flutter_secure_storage_linux_plugin_dispose(GObject *object)
{
  G_OBJECT_CLASS(flutter_secure_storage_linux_plugin_parent_class)->dispose(object);
}

static void flutter_secure_storage_linux_plugin_class_init(
    FlutterSecureStorageLinuxPluginClass *klass)
{
  G_OBJECT_CLASS(klass)->dispose = flutter_secure_storage_linux_plugin_dispose;
}

static void
flutter_secure_storage_linux_plugin_init(FlutterSecureStorageLinuxPlugin *self) {}

static void method_call_cb(FlMethodChannel *channel, FlMethodCall *method_call,
                           gpointer user_data)
{
  FlutterSecureStorageLinuxPlugin *plugin = flutter_secure_storage_linux_plugin(user_data);
  flutter_secure_storage_linux_plugin_handle_method_call(plugin, method_call);
}

void flutter_secure_storage_linux_plugin_register_with_registrar(
    FlPluginRegistrar *registrar)
{
  FlutterSecureStorageLinuxPlugin *plugin = flutter_secure_storage_linux_plugin(
      g_object_new(flutter_secure_storage_linux_plugin_get_type(), nullptr));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar),
      "plugins.it_nomads.com/flutter_secure_storage", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      channel, method_call_cb, g_object_ref(plugin), g_object_unref);
  g_autofree gchar *label =
      g_strdup_printf("%s/FlutterSecureStorage", APPLICATION_ID);
  g_autofree gchar *account = g_strdup_printf("%s.secureStorage", APPLICATION_ID);
  keyring.setLabel(label);
  keyring.addAttribute("account", account);
  g_object_unref(plugin);
}
