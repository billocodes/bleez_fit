#include "cook.h"
#include "food_data.h"
#include "text_utils.h"
#include <cctype>
#include <cmath>
#include <cstdlib>

const int MAX_STEPS = 12;

// Example: "Boil for 10 minutes, then drain." gives 600 seconds.
int findTimerSeconds(const std::string& step) {
    int n = step.length();
    for (int i = 0; i < n; i++) {
        bool startsNumber = isdigit((unsigned char)step[i]) &&
                            (i == 0 || !isdigit((unsigned char)step[i - 1]));
        if (!startsNumber) continue;

        int value = 0;                                   // read all the digits of the number
        int j = i;
        while (j < n && isdigit((unsigned char)step[j])) {
            value = value * 10 + (step[j] - '0');
            j++;
        }
        while (j < n && step[j] == ' ') j++;             // skip the spaces after the number
        std::string word;                                // read the word after the number (minutes or seconds)
        while (j < n && isalpha((unsigned char)step[j])) {
            word += (char)tolower((unsigned char)step[j]);
            j++;
        }
        if (word.compare(0, 6, "minute") == 0) return value * 60;
        if (word.compare(0, 6, "second") == 0) return value;
        i = j - 1;                                       // it was not a time, so keep searching
    }
    return 0;
}

// An amount like 307 g looks strange in a recipe, so big amounts are rounded to the nearest 5 g.
static double niceGrams(double grams) {
    if (grams >= 50) return floor(grams / 5.0 + 0.5) * 5.0;
    return floor(grams + 0.5);
}

static std::string toolNames(int flags) {
    std::string names;
    if (flags & TOOL_STOVE)      names += "Stove, ";
    if (flags & TOOL_OVEN)       names += "Oven, ";
    if (flags & TOOL_MICROWAVE)  names += "Microwave, ";
    if (flags & TOOL_BLENDER)    names += "Blender, ";
    if (flags & TOOL_AIRFRYER)   names += "Air fryer, ";
    if (flags & TOOL_GRILL)      names += "Grill, ";
    if (flags & TOOL_RICECOOKER) names += "Rice cooker, ";
    if (names.empty()) return "No cooking needed";
    return names.substr(0, names.length() - 2);          // remove the last comma and space
}

std::string buildCookGuide(int recipeId, int servings) {
    if (recipeId < 0 || recipeId >= NUM_RECIPES) return "";
    if (servings < 1) servings = 1;
    if (servings > 12) servings = 12;
    const Recipe& rec = RECIPES[recipeId];
    double scale = (double)servings / rec.servings;      // example: a recipe for 2 changed to 4 servings is multiplied by 2

    std::string out = "H|" + std::string(rec.name) + "|" + std::to_string(servings) + "|" +
                      std::to_string(rec.minutes) + "|" + rec.cuisine + "|" +
                      toolNames(rec.toolsNeeded) + "\n";

    for (int i = 0; i < rec.count; i++) {
        double grams = niceGrams(rec.items[i].grams * scale);
        out += "I|" + std::string(FOODS[rec.items[i].foodId].name) + "|" +
               std::to_string((int)grams) + "\n";
    }

    std::string steps[MAX_STEPS];
    int n = splitBy(rec.prep, ';', steps, MAX_STEPS);
    for (int i = 0; i < n; i++) {
        std::string text = cleanText(steps[i]);          // reuse cleanText to check if the step is empty
        if (text.empty()) continue;
        // cleanText makes the text lowercase, so for showing we use the original text without leading spaces
        std::string shown = steps[i];
        while (!shown.empty() && shown[0] == ' ') shown.erase(0, 1);
        out += "S|" + shown + "|" + std::to_string(findTimerSeconds(shown)) + "\n";
    }
    return out;
}
