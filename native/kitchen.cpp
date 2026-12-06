#include "kitchen.h"
#include "food_data.h"
#include "text_utils.h"
#include <fstream>
#include <cstdlib>

const int MAX_WORDS = 20;

// Example: "Stove, OVEN" gives TOOL_STOVE | TOOL_OVEN. The | operator switches the bits on.
int toolFlagsFromCsv(const std::string& csv) {
    std::string words[MAX_WORDS];
    int n = splitBy(csv, ',', words, MAX_WORDS);
    int flags = 0;
    for (int i = 0; i < n; i++) {
        std::string w = cleanText(words[i]);
        if (w == "stove")          flags |= TOOL_STOVE;
        else if (w == "oven")      flags |= TOOL_OVEN;
        else if (w == "microwave") flags |= TOOL_MICROWAVE;
        else if (w == "blender")   flags |= TOOL_BLENDER;
        else if (w == "airfryer" || w == "air fryer") flags |= TOOL_AIRFRYER;
        else if (w == "grill")     flags |= TOOL_GRILL;
        else if (w == "ricecooker" || w == "rice cooker" ||
                 w == "instant pot" || w == "rice cooker / instant pot")
                                   flags |= TOOL_RICECOOKER;
        // any other text (like "No cooking - just assembling") does not switch on any bit
    }
    return flags;
}

// "vegetarian" and "vegan" are shortcuts that switch on several flags at once.
int avoidFlagsFromCsv(const std::string& csv) {
    std::string words[MAX_WORDS];
    int n = splitBy(csv, ',', words, MAX_WORDS);
    int flags = 0;
    for (int i = 0; i < n; i++) {
        std::string w = cleanText(words[i]);
        if (w == "meat")            flags |= AVOID_MEAT;
        else if (w == "fish")       flags |= AVOID_FISH;
        else if (w == "dairy")      flags |= AVOID_DAIRY;
        else if (w == "gluten")     flags |= AVOID_GLUTEN;
        else if (w == "nuts")       flags |= AVOID_NUTS;
        else if (w == "egg")        flags |= AVOID_EGG;
        else if (w == "vegetarian") flags |= AVOID_MEAT | AVOID_FISH;
        else if (w == "vegan")      flags |= AVOID_MEAT | AVOID_FISH | AVOID_DAIRY | AVOID_EGG;
    }
    return flags;
}

// The profile is saved as plain text, so we can open the file and check it easily:
//   bleez_profile_v1
//   tools=5
//   setup_done=1
bool saveProfile(const std::string& path, int toolFlags) {
    std::ofstream out(path.c_str());
    if (!out.is_open()) return false;
    out << "bleez_profile_v1\n";
    out << "tools=" << toolFlags << "\n";
    out << "setup_done=1\n";
    return out.good();
}

int loadProfile(const std::string& path) {
    std::ifstream in(path.c_str());
    if (!in.is_open()) return -1;                 // the file does not exist, so this is the first launch
    std::string line;
    std::getline(in, line);
    if (line != "bleez_profile_v1") return -1;    // the first line is wrong, so the file is damaged
    int tools = -1;
    bool done = false;
    while (std::getline(in, line)) {
        if (line.compare(0, 6, "tools=") == 0) tools = atoi(line.c_str() + 6);
        if (line == "setup_done=1") done = true;
    }
    if (!done || tools < 0) return -1;
    return tools;
}
