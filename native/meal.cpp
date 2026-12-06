#include "meal.h"
#include "text_utils.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <vector>

namespace {

struct Match {
    int food = -1;
    const char* kind = "";
    double conf = 0;
    std::string via;                       // the alias or fuzzy word that matched, used in messages
};

struct Item {
    int food;
    std::string typed;
    double grams;
    double kcal, protein, carbs, fat;
    const char* matchKind;
    const char* amountKind;
};

std::string num(double v, int decimals) {
    char buf[40];
    std::snprintf(buf, sizeof(buf), "%.*f", decimals, v);
    return buf;
}

bool isIn(const std::string& w, const char* const list[], int n) {
    for (int i = 0; i < n; i++) if (w == list[i]) return true;
    return false;
}

// ---------------------------------------------------------------- words

const char* const SEPARATOR_WORDS[] = {"and", "with", "plus", "then", "on", "topped", "alongside", "w/"};
const char* const FILLER_WORDS[] = {"of", "some", "the", "my", "cooked", "boiled", "grilled", "baked",
    "roasted", "steamed", "fresh", "raw", "plain", "homemade", "hot", "cold", "organic", "about",
    "approx", "around", "roughly", "just", "bit", "portion", "pieces", "piece", "had", "ate", "eaten",
    "for", "breakfast", "lunch", "dinner", "snack", "i", "to"};

// turns words like "two" or "half" into numbers
bool numberWord(const std::string& w, double& v) {
    static const char* const names[] = {"a", "an", "one", "two", "three", "four", "five", "six",
                                        "seven", "eight", "nine", "ten", "half", "couple"};
    static const double vals[] = {1, 1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 0.5, 2};
    for (int i = 0; i < 14; i++) if (w == names[i]) { v = vals[i]; return true; }
    return false;
}

// Turns a unit word like "grams" or "cups" into one standard unit ("g", "cup").
// Returns "" if the word is not a unit.
std::string unitOf(const std::string& w) {
    struct U { const char* from; const char* to; };
    static const U table[] = {
        {"g","g"},{"gr","g"},{"gram","g"},{"grams","g"},{"gm","g"},
        {"kg","kg"},{"kgs","kg"},{"kilo","kg"},{"kilos","kg"},{"kilogram","kg"},{"kilograms","kg"},
        {"oz","oz"},{"ounce","oz"},{"ounces","oz"},{"lb","lb"},{"lbs","lb"},{"pound","lb"},{"pounds","lb"},
        {"ml","ml"},{"milliliter","ml"},{"milliliters","ml"},{"millilitre","ml"},{"millilitres","ml"},
        {"l","l"},{"liter","l"},{"liters","l"},{"litre","l"},{"litres","l"},
        {"cup","cup"},{"cups","cup"},{"tbsp","tbsp"},{"tbs","tbsp"},{"tbsps","tbsp"},{"tablespoon","tbsp"},
        {"tablespoons","tbsp"},{"tsp","tsp"},{"tsps","tsp"},{"teaspoon","tsp"},{"teaspoons","tsp"},
        {"slice","piece"},{"slices","piece"},{"pc","piece"},{"pcs","piece"},{"stick","piece"},{"sticks","piece"},
        {"glass","glass"},{"glasses","glass"},{"can","can"},{"cans","can"},{"bottle","can"},{"bottles","can"},
        {"scoop","scoop"},{"scoops","scoop"},{"serving","serving"},{"servings","serving"},
        {"handful","handful"},{"bowl","serving"},{"bowls","serving"},{"plate","serving"},{"plates","serving"},
    };
    for (size_t i = 0; i < sizeof(table) / sizeof(table[0]); i++)
        if (w == table[i].from) return table[i].to;
    return "";
}

// Reads the number at the start of a word. Examples: "150g" gives 150 and the rest "g",
// "1/2" gives 0.5, "2.5" gives 2.5.
bool parseNumber(const std::string& tok, double& value, std::string& rest) {
    size_t i = 0;
    while (i < tok.size() && (isdigit((unsigned char)tok[i]) || tok[i] == '.' || tok[i] == ',' || tok[i] == '/')) i++;
    if (i == 0 || !isdigit((unsigned char)tok[0])) return false;
    std::string n = tok.substr(0, i);
    rest = tok.substr(i);
    size_t slash = n.find('/');
    if (slash != std::string::npos) {
        double a = atof(n.substr(0, slash).c_str()), b = atof(n.substr(slash + 1).c_str());
        if (b == 0) return false;
        value = a / b;
    } else {
        for (size_t k = 0; k < n.size(); k++) if (n[k] == ',') n[k] = '.';
        value = atof(n.c_str());
    }
    if (rest == "x") rest = "";
    if (!rest.empty() && unitOf(rest).empty()) return false;   // "7up" is a name, not a number
    return true;
}

// ---------------------------------------------------------------- matching

// position of a food in MEAL_FOODS, or -1 if it is not there
int foodIndex(const std::string& name) {
    for (int i = 0; i < NUM_MEAL_FOODS; i++) if (name == MEAL_FOODS[i].name) return i;
    return -1;
}

// finds the food that an alias points to, or -1 if the alias does not exist
int aliasTarget(const std::string& name) {
    for (int i = 0; i < NUM_MEAL_ALIASES; i++)
        if (name == MEAL_ALIASES[i].from) return foodIndex(MEAL_ALIASES[i].to);
    return -1;
}

// Looks for an exact food name or an alias. Returns the index (or -1) and sets kind to EXACT or ALIAS.
int lookup(const std::string& name, const char*& kind) {
    int id = foodIndex(name);
    if (id >= 0) { kind = "EXACT"; return id; }
    id = aliasTarget(name);
    if (id >= 0) { kind = "ALIAS"; return id; }
    return -1;
}

// counts how many words are in the text
int countWords(const std::string& s) {
    int n = 0; bool in = false;
    for (size_t i = 0; i < s.size(); i++) {
        if (s[i] != ' ' && !in) { n++; in = true; }
        if (s[i] == ' ') in = false;
    }
    return n;
}

Match findFood(const std::string& phrase) {
    Match m;
    const char* kind = "";
    int id = lookup(phrase, kind);
    if (id >= 0) { m.food = id; m.kind = kind; m.conf = (kind[0] == 'E') ? 1.0 : 0.97; return m; }

    // try the singular and plural forms of the whole phrase
    std::vector<std::string> variants;
    if (phrase.size() > 3 && phrase.compare(phrase.size() - 3, 3, "ies") == 0)
        variants.push_back(phrase.substr(0, phrase.size() - 3) + "y");
    if (phrase.size() > 2 && phrase.compare(phrase.size() - 2, 2, "es") == 0)
        variants.push_back(phrase.substr(0, phrase.size() - 2));
    if (phrase.size() > 1 && phrase[phrase.size() - 1] == 's')
        variants.push_back(phrase.substr(0, phrase.size() - 1));
    variants.push_back(phrase + "s");
    variants.push_back(phrase + "es");
    for (size_t i = 0; i < variants.size(); i++) {
        id = lookup(variants[i], kind);
        if (id >= 0) { m.food = id; m.kind = "PLURAL"; m.conf = 0.95; return m; }
    }

    int words = countWords(phrase);
    std::string padded = " " + phrase + " ";

    // contains: a known food name or alias is inside the phrase (whole words only). In English the
    // main food is usually the last word ("coffee latte" is a latte), so the match that ends last
    // wins. If two matches end at the same place, the longer one wins.
    if (words <= 4) {
        int bestId = -1;
        size_t bestEnd = 0, bestLen = 0;
        std::string bestText;
        for (int i = 0; i < NUM_MEAL_FOODS + NUM_MEAL_ALIASES; i++) {
            bool isFood = i < NUM_MEAL_FOODS;
            std::string n = isFood ? MEAL_FOODS[i].name : MEAL_ALIASES[i - NUM_MEAL_FOODS].from;
            size_t pos = padded.find(" " + n + " ");
            if (pos == std::string::npos) continue;
            int target = isFood ? i : foodIndex(MEAL_ALIASES[i - NUM_MEAL_FOODS].to);
            if (target < 0) continue;
            size_t end = pos + n.size();
            if (end > bestEnd || (end == bestEnd && n.size() > bestLen)) {
                bestEnd = end; bestLen = n.size(); bestId = target; bestText = n;
            }
        }
        if (bestId >= 0) {
            int covered = countWords(bestText);
            if (covered > words) covered = words;
            m.food = bestId; m.kind = "CONTAINS";
            m.conf = 0.92 * (0.6 + 0.4 * (double)covered / (double)words);
            return m;
        }
    }

    // fuzzy: the user probably made a typo in a known name (one or two words)
    if (phrase.size() >= 3 && words <= 2) {
        int limit = (phrase.size() <= 4) ? 1 : 2;
        int bestDist = limit + 1, bestId = -1;
        std::string via;
        for (int i = 0; i < NUM_MEAL_FOODS; i++) {
            int d = editDistance(phrase, MEAL_FOODS[i].name);
            if (d < bestDist) { bestDist = d; bestId = i; via = MEAL_FOODS[i].name; }
        }
        for (int i = 0; i < NUM_MEAL_ALIASES; i++) {
            int d = editDistance(phrase, MEAL_ALIASES[i].from);
            int t = (d < bestDist) ? foodIndex(MEAL_ALIASES[i].to) : -1;
            if (t >= 0) { bestDist = d; bestId = t; via = MEAL_ALIASES[i].from; }
        }
        if (bestId >= 0) { m.food = bestId; m.kind = "FUZZY"; m.conf = 0.8; m.via = via; return m; }
    }
    return m;
}

// ---------------------------------------------------------------- grams

// Converts a quantity and a unit into grams for this food. amountKind says how reliable the result is.
double toGrams(const MealFood& f, double qty, const std::string& unit, const char*& amountKind) {
    amountKind = "UNIT";
    if (unit == "g")  { amountKind = "EXACT"; return qty; }
    if (unit == "kg") { amountKind = "EXACT"; return qty * 1000; }
    if (unit == "oz") { amountKind = "EXACT"; return qty * 28.35; }
    if (unit == "lb") { amountKind = "EXACT"; return qty * 453.6; }
    if (unit == "ml") { amountKind = "EXACT"; return qty; }
    if (unit == "l")  { amountKind = "EXACT"; return qty * 1000; }
    if (unit == "cup")   return qty * (f.cupG > 0 ? f.cupG : 200.0);
    if (unit == "tbsp")  return qty * (f.tbspG > 0 ? f.tbspG : (f.cupG > 0 ? f.cupG / 16.0 : 15.0));
    if (unit == "tsp")   return qty * (f.tbspG > 0 ? f.tbspG / 3.0 : (f.cupG > 0 ? f.cupG / 48.0 : 5.0));
    if (unit == "glass") return qty * (f.cupG > 0 ? f.cupG : 240.0);
    if (unit == "scoop") return qty * (f.pieceG > 0 ? f.pieceG : 30.0);
    if (unit == "handful") return qty * (f.defaultG < 30 ? f.defaultG : 30.0);
    if (unit == "serving") return qty * f.defaultG;
    // piece, can or just a number ("2 eggs")
    return qty * (f.pieceG > 0 ? f.pieceG : f.defaultG);
}

}  // namespace

std::string analyzeMeal(const std::string& raw) {
    std::string text = cleanText(raw);
    if (text.empty()) return "R|EMPTY|0|0|0|0|0|0\n";

    // ---- 1. split the text into words, putting "|" between one food and the next
    std::string spaced;
    for (size_t i = 0; i < text.size(); i++) {
        char c = text[i];
        if (c == ',' && i > 0 && i + 1 < text.size() && isdigit((unsigned char)text[i - 1]) &&
            isdigit((unsigned char)text[i + 1])) spaced += ',';              // decimal comma "1,5"
        else if (c == ',' || c == ';' || c == '+' || c == '&' || c == '\n') spaced += " | ";
        else if (c == '.' && i > 0 && i + 1 < text.size() && isdigit((unsigned char)text[i - 1]) &&
                 isdigit((unsigned char)text[i + 1])) spaced += '.';        // decimal point
        else if (c == '(' || c == ')' || c == '.' || c == '!' || c == '?' || c == ':' || c == '"') spaced += ' ';
        else spaced += c;
    }
    std::vector<std::vector<std::string> > segments(1);
    {
        std::string word;
        std::vector<std::string> words;
        for (size_t i = 0; i <= spaced.size(); i++) {
            if (i == spaced.size() || spaced[i] == ' ') {
                if (!word.empty()) words.push_back(word);
                word.clear();
            } else word += spaced[i];
        }
        for (size_t i = 0; i < words.size(); i++) {
            if (words[i] == "|" || isIn(words[i], SEPARATOR_WORDS, 8)) {
                if (!segments.back().empty()) segments.push_back(std::vector<std::string>());
            } else segments.back().push_back(words[i]);
        }
        if (segments.back().empty()) segments.pop_back();
    }

    std::vector<Item> items;
    std::vector<std::string> unknown, warnings;
    std::vector<std::string> assumed, fuzzyNotes, friedNotes;
    double scoreSum = 0;
    int defaulted = 0;
    bool unrealistic = false;

    // ---- 2. every segment is one food
    for (size_t s = 0; s < segments.size(); s++) {
        const std::vector<std::string>& toks = segments[s];
        double qty = -1;
        std::string unit;
        double sizeMult = 1.0;
        bool fried = false;
        std::vector<std::string> nameWords;

        for (size_t i = 0; i < toks.size(); i++) {
            const std::string& t = toks[i];
            double v; std::string rest;
            if (qty < 0 && parseNumber(t, v, rest)) {
                qty = v;
                if (!rest.empty()) unit = unitOf(rest);
                else if (i + 1 < toks.size() && !unitOf(toks[i + 1]).empty()) { unit = unitOf(toks[i + 1]); i++; }
            } else if (qty < 0 && nameWords.empty() && numberWord(t, v)) {
                qty = v;
                if (i + 1 < toks.size() && !unitOf(toks[i + 1]).empty()) { unit = unitOf(toks[i + 1]); i++; }
            } else if (unit.empty() && nameWords.empty() && !unitOf(t).empty() && unitOf(t) != "g" && unitOf(t) != "l") {
                unit = unitOf(t);                    // "cup of rice" (no number) = 1 cup
                if (qty < 0) qty = 1;
            } else if (t == "large" || t == "big" || t == "huge") sizeMult = 1.3;
            else if (t == "small" || t == "little" || t == "mini" || t == "tiny") sizeMult = 0.7;
            else if (t == "double") { if (qty < 0) qty = 2; else qty *= 2; }
            else if (t == "fried" || t == "deep-fried" || t == "pan-fried") fried = true;
            else if (isIn(t, FILLER_WORDS, (int)(sizeof(FILLER_WORDS) / sizeof(FILLER_WORDS[0])))) continue;
            else nameWords.push_back(t);
        }
        if (nameWords.empty()) continue;             // for example only "100 g" was typed, so there is no food name to look up

        std::string phrase;
        for (size_t i = 0; i < nameWords.size(); i++) phrase += (i ? " " : "") + nameWords[i];

        // "fried chicken" and "fried egg" are separate foods in our table; for other foods, fried means extra oil
        Match m;
        if (fried) {
            Match withFried = findFood("fried " + phrase);
            if (withFried.food >= 0 && (withFried.kind[0] == 'E' || withFried.kind[0] == 'A')) { m = withFried; fried = false; }
        }
        if (m.food < 0) m = findFood(phrase);
        if (m.food < 0) { unknown.push_back(phrase); continue; }

        const MealFood& f = MEAL_FOODS[m.food];
        double grams;
        const char* amountKind;
        if (qty < 0) {                               // no amount typed, so use the usual portion
            grams = f.defaultG * sizeMult;
            amountKind = "DEFAULT";
            defaulted++;
            assumed.push_back(f.name);
        } else {
            grams = toGrams(f, qty, unit, amountKind);
            if (amountKind[0] != 'E') grams *= sizeMult;
            if (unit.empty() && f.pieceG <= 0) { amountKind = "DEFAULT"; defaulted++; assumed.push_back(f.name); }
        }
        if (grams > 2500) unrealistic = true;

        Item it;
        it.food = m.food;
        it.typed = phrase;
        it.grams = grams;
        it.kcal = f.kcal * grams / 100.0;
        it.protein = f.protein * grams / 100.0;
        it.carbs = f.carbs * grams / 100.0;
        it.fat = f.fat * grams / 100.0;
        if (fried) {                                 // frying adds about 6 g of oil for every 100 g of food
            double oil = 0.06 * grams;
            it.fat += oil;
            it.kcal += oil * 9.0;
            friedNotes.push_back(f.name);
        }
        it.matchKind = m.kind;
        it.amountKind = amountKind;
        items.push_back(it);
        scoreSum += m.conf;
        if (m.kind[0] == 'F') fuzzyNotes.push_back("'" + phrase + "' was read as " + f.name + ".");
    }

    // ---- 3. totals and confidence
    int total = (int)(items.size() + unknown.size());
    if (total == 0) return "R|EMPTY|0|0|0|0|0|0\n";

    double kcal = 0, pr = 0, cb = 0, ft = 0, grams = 0;
    for (size_t i = 0; i < items.size(); i++) {
        kcal += items[i].kcal; pr += items[i].protein; cb += items[i].carbs; ft += items[i].fat;
        grams += items[i].grams;
    }
    double confidence = 100.0 * scoreSum / total;
    confidence -= 3.0 * (defaulted > 3 ? 3 : defaulted);        // lower the confidence when amounts were guessed (at most 9 points)
    if (unrealistic || kcal > 6000) {
        confidence -= 30;
        warnings.push_back("W|UNREALISTIC|That amount looks unusually large. Please double-check it.\n");
    }
    if (confidence < 0) confidence = 0;
    if (items.empty()) confidence = 0;

    std::string status = items.empty() ? "UNKNOWN" : (unknown.empty() ? "OK" : "PARTIAL");

    // ---- 4. build the output text
    std::string out = "R|" + status + "|" + num(confidence, 0) + "|" + num(kcal, 0) + "|" + num(pr, 1) +
                      "|" + num(cb, 1) + "|" + num(ft, 1) + "|" + num(grams, 0) + "\n";
    std::string desc;
    for (size_t i = 0; i < items.size(); i++) {
        std::string n = MEAL_FOODS[items[i].food].name;
        if (i == 0 && !n.empty()) n[0] = (char)toupper((unsigned char)n[0]);
        desc += (i ? ", " : "") + n + " (" + num(items[i].grams, 0) + " g)";
    }
    if (!desc.empty()) out += "D|" + desc + "\n";
    for (size_t i = 0; i < items.size(); i++) {
        const Item& it = items[i];
        out += "I|" + std::string(MEAL_FOODS[it.food].name) + "|" + it.typed + "|" + num(it.grams, 0) + "|" +
               num(it.kcal, 0) + "|" + num(it.protein, 1) + "|" + num(it.carbs, 1) + "|" + num(it.fat, 1) +
               "|" + it.matchKind + "|" + it.amountKind + "\n";
    }
    for (size_t i = 0; i < unknown.size(); i++) out += "U|" + unknown[i] + "\n";
    if (!unknown.empty()) {
        std::string list;
        for (size_t i = 0; i < unknown.size(); i++) list += (i ? ", " : "") + unknown[i];
        out += "W|UNKNOWN_FOOD|Not recognised: " + list + ".\n";
    }
    if (!assumed.empty()) {
        std::string list;
        for (size_t i = 0; i < assumed.size(); i++) list += (i ? ", " : "") + assumed[i];
        out += "W|PORTION_ASSUMED|No amount given, so a typical portion was assumed for: " + list + ".\n";
    }
    for (size_t i = 0; i < fuzzyNotes.size(); i++) out += "W|FUZZY|" + fuzzyNotes[i] + "\n";
    if (!friedNotes.empty()) {
        std::string list;
        for (size_t i = 0; i < friedNotes.size(); i++) list += (i ? ", " : "") + friedNotes[i];
        out += "W|FRIED|Added cooking oil for fried: " + list + ".\n";
    }
    for (size_t i = 0; i < warnings.size(); i++) out += warnings[i];
    return out;
}
