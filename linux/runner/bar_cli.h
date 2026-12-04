#ifndef FLUTTER_BAR_CLI_H_
#define FLUTTER_BAR_CLI_H_

// Commands run in the resident Bar over D-Bus; they never start one.
bool is_bar_cli(int argc, char** argv);
int run_bar_cli(int argc, char** argv);

#endif  // FLUTTER_BAR_CLI_H_
