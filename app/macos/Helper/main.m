#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <stdbool.h>

typedef struct MacOsHostCallbacks {
  void *user_data;
  bool (*is_app_running)(void *user_data);
  bool (*launch_app_at_path)(void *user_data, const char *app_path);
} MacOsHostCallbacks;

extern int keeva_native_host_run_macos(const MacOsHostCallbacks *callbacks);

static bool is_app_running(void *user_data) {
  (void)user_data;
  @autoreleasepool {
    NSArray<NSRunningApplication *> *apps =
        [NSRunningApplication runningApplicationsWithBundleIdentifier:@"tech.taicheng.keeva"];
    for (NSRunningApplication *app in apps) {
      if (!app.isTerminated) {
        return true;
      }
    }
    return false;
  }
}

static bool launch_app_at_path(void *user_data, const char *app_path) {
  (void)user_data;
  if (app_path == NULL) {
    return false;
  }
  @autoreleasepool {
    NSString *path = [NSString stringWithUTF8String:app_path];
    if (path == nil) {
      return false;
    }
    NSURL *url = [NSURL fileURLWithPath:path isDirectory:YES];
    NSWorkspaceOpenConfiguration *config = [NSWorkspaceOpenConfiguration configuration];
    config.activates = YES;
    config.createsNewApplicationInstance = NO;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block BOOL launched = NO;
    [[NSWorkspace sharedWorkspace]
        openApplicationAtURL:url
               configuration:config
           completionHandler:^(NSRunningApplication *app, NSError *error) {
             launched = (app != nil && error == nil);
             dispatch_semaphore_signal(done);
           }];
    dispatch_time_t timeout = dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC);
    return dispatch_semaphore_wait(done, timeout) == 0 && launched;
  }
}

int main(int argc, const char *argv[]) {
  (void)argc;
  (void)argv;
  MacOsHostCallbacks callbacks = {
      .user_data = NULL,
      .is_app_running = is_app_running,
      .launch_app_at_path = launch_app_at_path,
  };
  return keeva_native_host_run_macos(&callbacks);
}
