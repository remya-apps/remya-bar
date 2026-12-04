#ifndef RUNNER_BAR_ICON_FILES_H_
#define RUNNER_BAR_ICON_FILES_H_

#include <gdk-pixbuf/gdk-pixbuf.h>

#include <string>
#include <vector>

constexpr int kBarIconSize = 64;

// Each worker keeps the directory list for its most recent tray theme path.
class BarIconFiles {
 public:
  std::string desktop_theme;
  std::vector<std::string> desktop_paths;

  GdkPixbuf* load(const std::string& name, const std::string& theme_path,
                  const std::string& default_file, bool picture);

 private:
  std::string custom_path_;
  std::vector<std::string> custom_dirs_;
};

#endif  // RUNNER_BAR_ICON_FILES_H_
