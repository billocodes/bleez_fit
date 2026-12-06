#include "pantry.h"
#include "text_utils.h"
#include <cstdlib>

double pantryGrams[NUM_FOODS];
std::string pantryReport;

const int MAX_ITEMS = 100;

// Changes an everyday word into the official food name, for example "chicken" becomes
// "chicken breast". If there is no alias, the name stays the same.
static std::string applyAlias(const std::string& name) {
    for (int i = 0; i < NUM_ALIASES; i++)
        if (name == ALIASES[i].from) return ALIASES[i].to;
    return name;
}

// Looks for the exact name in the FOODS array. Returns its index, or -1 if it is not there.
static int findExact(const std::string& name) {
    for (int i = 0; i < NUM_FOODS; i++)
        if (name == FOODS[i].name) return i;
    return -1;
}

// Short names are allowed only 1 mistake, longer names up to 2.
// Without this limit, a word like "egg" would match almost any other 3-letter word.
static int allowedMistakes(const std::string& name) {
    return (name.length() <= 4) ? 1 : 2;
}

// Fuzzy search: finds the food (or alias) whose name is closest to what the user typed, using edit distance.
static int findFuzzy(const std::string& name) {
    int limit = allowedMistakes(name);
    int bestId = -1, bestDist = limit + 1;
    for (int i = 0; i < NUM_FOODS; i++) {
        int d = editDistance(name, FOODS[i].name);
        if (d < bestDist) { bestDist = d; bestId = i; }
    }
    for (int i = 0; i < NUM_ALIASES; i++) {
        int d = editDistance(name, ALIASES[i].from);
        if (d < bestDist) {
            int id = findExact(ALIASES[i].to);
            if (id >= 0) { bestDist = d; bestId = id; }
        }
    }
    return bestId;
}

// Reads the quantity text as a number. Returns -1 if it is not a valid positive number.
static double parseQuantity(const std::string& text) {
    std::string t = cleanText(text);
    if (t.empty()) return -1;
    char* end = 0;
    double value = strtod(t.c_str(), &end);
    if (*end != '\0') return -1;                 // there are extra letters after the number, so it is not valid
    if (value <= 0 || value > 100000) return -1; // zero, negative or too big
    return value;
}

// raw looks like: "chicken breast:300;rice;tomatoes:2" (name:grams, items separated by ;)
int syncPantry(const std::string& raw) {
    for (int i = 0; i < NUM_FOODS; i++) pantryGrams[i] = 0;   // clear the old pantry first
    pantryReport = "";

    std::string items[MAX_ITEMS];
    int n = splitBy(raw, ';', items, MAX_ITEMS);
    int recognised = 0;

    for (int i = 0; i < n; i++) {
        if (cleanText(items[i]).empty()) continue;            // ignore empty items

        // separate the name and the quantity at the colon
        size_t colon = items[i].find(':');
        std::string namePart = items[i];
        double qty = -1;
        if (colon != std::string::npos) {
            namePart = items[i].substr(0, colon);
            qty = parseQuantity(items[i].substr(colon + 1));
        }

        std::string name = applyAlias(cleanText(namePart));   // clean the name and apply the alias
        std::string status = "EXACT";
        int id = findExact(name);
        if (id < 0) { id = findFuzzy(name); status = "FUZZY"; }
        if (id < 0) {                                         // food not found: write UNKNOWN in the report and skip it
            pantryReport += "UNKNOWN|" + name + "||0\n";
            continue;
        }

        double grams = (qty > 0) ? qty : FOODS[id].defaultGrams;  // use the default portion if the user did not write a quantity
        pantryGrams[id] += grams;                                 // add the grams to the pantry array
        recognised++;
        pantryReport += status + "|" + name + "|" + FOODS[id].name + "|" +
                        std::to_string((int)(grams + 0.5)) + "\n";
    }
    return recognised;
}