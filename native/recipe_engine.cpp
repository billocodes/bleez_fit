#include "recipe_engine.h"
#include "food_data.h"
#include "pantry.h"
#include <cmath>
#include <cstdio>

const int MAX_TOP = 10;   // the largest number of suggestions we allow

struct Match {
    int recipeId;
    double kcal, protein, carbs, fat;   // per serving
    double coverage;                    // 0.0 .. 1.0
    double score;                       // 0 .. 100
};

const int MAX_MISSING_LIMIT = 10;   // upper limit for maxMissing, to protect against wrong input

// Measures how far the actual value is from the target: 0 means perfect, 1 means 100% or more away.
static double gap(double actual, double target) {
    if (target <= 0) target = 1;                // avoid dividing by zero (Week 4)
    double e = fabs(actual - target) / target;
    return (e > 1.0) ? 1.0 : e;
}

// Fit score: how close one serving is to the targets. Calories count the most (50%),
// then protein (20%), carbs (15%) and fat (15%).
static double fitScore(const Match& m, double tk, double tp, double tc, double tf) {
    double error = 0.50 * gap(m.kcal, tk) + 0.20 * gap(m.protein, tp) +
                   0.15 * gap(m.carbs, tc) + 0.15 * gap(m.fat, tf);
    return (1.0 - error) * 100.0;
}

// Keeps only the best N matches. If the array is not full we just add the new match,
// otherwise we find the worst one and replace it if the new match is better.
static int pushTopN(Match top[], int count, int topN, const Match& m) {
    if (count < topN) { top[count] = m; return count + 1; }
    int worst = 0;
    for (int i = 1; i < count; i++)
        if (top[i].score < top[worst].score) worst = i;
    if (m.score > top[worst].score) top[worst] = m;
    return count;
}

// Selection sort: puts the highest score first (Week 10).
static void sortByScore(Match top[], int count) {
    for (int i = 0; i < count - 1; i++) {
        int best = i;
        for (int j = i + 1; j < count; j++)
            if (top[j].score > top[best].score) best = j;
        Match tmp = top[i]; top[i] = top[best]; top[best] = tmp;
    }
}

std::string suggestMeals(int toolFlags, int avoidFlags,
                         double tk, double tp, double tc, double tf,
                         int topN, int maxMissing) {
    if (topN < 1) topN = 1;
    if (topN > MAX_TOP) topN = MAX_TOP;
    if (maxMissing < 0) maxMissing = 0;
    if (maxMissing > MAX_MISSING_LIMIT) maxMissing = MAX_MISSING_LIMIT;

    Match top[MAX_TOP];
    int count = 0;

    for (int r = 0; r < NUM_RECIPES; r++) {                 // check every recipe one by one
        const Recipe& rec = RECIPES[r];

        // Does the user have all the tools? toolsNeeded & ~toolFlags keeps only the tools the
        // user is missing. If any tool is missing, we skip this recipe.
        if ((rec.toolsNeeded & ~toolFlags) != 0) continue;

        // Check diet and allergies using all ingredients of the recipe, not only the ones in the pantry.
        int contains = 0;
        for (int i = 0; i < rec.count; i++) contains |= FOODS[rec.items[i].foodId].contains;
        if ((contains & avoidFlags) != 0) continue;

        // Coverage = ingredients the user has divided by ingredients the recipe needs.
        // Staples like cooking oil are not counted, we assume everyone has them.
        int needed = 0, matched = 0;
        double kcal = 0, prot = 0, carb = 0, fat = 0;
        for (int i = 0; i < rec.count; i++) {
            const Food& f = FOODS[rec.items[i].foodId];
            double g = rec.items[i].grams;
            if (!f.staple) {
                needed++;
                if (pantryGrams[rec.items[i].foodId] > 0) matched++;
            }
            kcal += f.kcal * g / 100.0;                     // the values are per 100 g, so convert them to the grams really used
            prot += f.protein * g / 100.0;
            carb += f.carbs * g / 100.0;
            fat  += f.fat * g / 100.0;
        }
        double coverage = (needed > 0) ? (double)matched / needed : 1.0;
        int missingCount = needed - matched;                // number of products the user must buy
        if (missingCount > maxMissing) continue;            // skip the recipe if the user would need to buy too many products

        Match m;
        m.recipeId = r;
        m.kcal = kcal / rec.servings;                       // nutrition for one serving
        m.protein = prot / rec.servings;
        m.carbs = carb / rec.servings;
        m.fat = fat / rec.servings;
        m.coverage = coverage;
        double fit = fitScore(m, tk, tp, tc, tf);           // how close the meal is to the targets
        m.score = 0.7 * fit + 0.3 * coverage * 100.0;   // final score: 70% fit, 30% coverage
        count = pushTopN(top, count, topN, m);              // keep it only if it is among the best N
    }

    sortByScore(top, count);                                // sort the best matches by score

    std::string result;
    for (int i = 0; i < count; i++) {
        const Recipe& rec = RECIPES[top[i].recipeId];
        std::string used, missing;                          // used = ingredients the user has, missing = ingredients to buy
        for (int k = 0; k < rec.count; k++) {
            int id = rec.items[k].foodId;
            if (pantryGrams[id] > 0) {
                if (!used.empty()) used += ",";
                used += FOODS[id].name;
            } else if (!FOODS[id].staple) {
                if (!missing.empty()) missing += ",";
                missing += FOODS[id].name;
            }
        }
        char line[2048];
        snprintf(line, sizeof(line), "%d|%s|%.0f|%.1f|%.1f|%.1f|%.0f|%.1f|%s|%s|%s|%d|%s\n",
                 top[i].recipeId, rec.name, top[i].kcal, top[i].protein,
                 top[i].carbs, top[i].fat, top[i].coverage * 100.0, top[i].score,
                 used.c_str(), missing.c_str(), rec.cuisine, rec.minutes, rec.prep);
        result += line;
    }
    return result;
}