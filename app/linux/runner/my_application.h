#ifndef RUNNER_MY_APPLICATION_H_
#define RUNNER_MY_APPLICATION_H_

#include <gtk/gtk.h>

#ifdef __cplusplus
#include <string>
#include <string_view>

std::string ResolveOsLocale();

inline bool IsChineseLocale(std::string_view locale) {
  return locale.size() >= 2 &&
         (locale[0] == 'z' || locale[0] == 'Z') &&
         (locale[1] == 'h' || locale[1] == 'H') &&
         (locale.size() == 2 || locale[2] == '-' || locale[2] == '_');
}
#endif

G_DECLARE_FINAL_TYPE(MyApplication, my_application, MY, APPLICATION, GtkApplication)

MyApplication* my_application_new();

#endif  // RUNNER_MY_APPLICATION_H_
