// kitchen.h - Flowchart B: kitchen setup (the tools become bit flags and are saved in a profile file).
#ifndef KITCHEN_H
#define KITCHEN_H
#include <string>

int toolFlagsFromCsv(const std::string& csv);    // example: "stove,oven" gives 3
int avoidFlagsFromCsv(const std::string& csv);   // example: "vegan,nuts" gives the combined AVOID flags
bool saveProfile(const std::string& path, int toolFlags);
int loadProfile(const std::string& path);        // returns the flags, or -1 if there is no profile yet

#endif
