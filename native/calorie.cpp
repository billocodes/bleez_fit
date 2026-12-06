#include "calorie.h"
#include <cmath>
#include <cstdio>
#include <vector>

namespace {

const double KCAL_PER_KG = 7700.0;      // about 7700 kcal are equal to 1 kg of body weight

// one warning: a short code (the app uses it) and a message (the user reads it)
struct Warn { std::string code, text; };

// keeps v between lo and hi
double clampD(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }
// rounds v to the nearest multiple of step
double roundTo(double v, double step) { return std::floor(v / step + 0.5) * step; }

// converts a number to text with a fixed number of decimals
std::string num(double v, int decimals) {
    char buf[40];
    std::snprintf(buf, sizeof(buf), "%.*f", decimals, v);
    return buf;
}

// builds the first output line (the R| line) from all the results
std::string resultLine(const std::string& status, int confidence, const std::string& method,
                       double bmr, double tdee, double kcal, double p, double c, double f,
                       double water, double sleep, double rate, double weeks,
                       double bmi, double mult) {
    return "R|" + status + "|" + std::to_string(confidence) + "|" + method + "|" +
           num(bmr, 0) + "|" + num(tdee, 0) + "|" + num(kcal, 0) + "|" + num(p, 0) + "|" +
           num(c, 0) + "|" + num(f, 0) + "|" + num(water, 0) + "|" + num(sleep, 1) + "|" +
           num(rate, 2) + "|" + num(weeks, 1) + "|" + num(bmi, 1) + "|" + num(mult, 2) + "\n";
}

// adds one W| line for every warning after the result line
std::string withWarnings(const std::string& head, const std::vector<Warn>& ws) {
    std::string out = head;
    for (size_t i = 0; i < ws.size(); i++)
        out += "W|" + ws[i].code + "|" + ws[i].text + "\n";
    return out;
}

// The lowest calories we ever recommend (1500 for men, 1200 for women).
double calorieFloor(int sex) { return sex == 0 ? 1500.0 : 1200.0; }

}  // namespace

std::string calcTargets(int sex, int age, double heightCm, double weightKg,
                        double bodyFatPct, int activity, int workoutsPerWeek,
                        int goal, double targetWeightKg, int daysToTarget) {
    std::vector<Warn> warns;

    // ---------- 1. validate input ----------
    if (sex != 0 && sex != 1)            warns.push_back({"BAD_SEX", "Choose male or female."});
    if (age < 15 || age > 90)            warns.push_back({"BAD_AGE", "Age must be between 15 and 90."});
    if (heightCm < 120 || heightCm > 230) warns.push_back({"BAD_HEIGHT", "Height must be between 120 and 230 cm."});
    if (weightKg < 30 || weightKg > 300) warns.push_back({"BAD_WEIGHT", "Weight must be between 30 and 300 kg."});
    if (bodyFatPct > 0 && (bodyFatPct < 3 || bodyFatPct > 60))
                                         warns.push_back({"BAD_BODYFAT", "Body fat must be between 3% and 60% (or left empty)."});
    if (activity < 0 || activity > 4)    warns.push_back({"BAD_ACTIVITY", "Activity level must be 0 to 4."});
    if (workoutsPerWeek < 0 || workoutsPerWeek > 14)
                                         warns.push_back({"BAD_WORKOUTS", "Workouts per week must be 0 to 14."});
    if (goal < 0 || goal > 3)            warns.push_back({"BAD_GOAL", "Unknown goal."});
    if (targetWeightKg != 0 && (targetWeightKg < 30 || targetWeightKg > 300))
                                         warns.push_back({"BAD_TARGET", "Target weight must be between 30 and 300 kg."});
    if (daysToTarget < 0 || daysToTarget > 3650)
                                         warns.push_back({"BAD_DAYS", "Target date is out of range."});
    if (!warns.empty())
        return withWarnings(resultLine("INVALID", 0, "none", 0,0,0,0,0,0,0,0,0,0,0,0), warns);

    int confidence = 100;
    bool adjusted = false;
    bool blocked = false;
    double bmi = weightKg / ((heightCm / 100.0) * (heightCm / 100.0));

    // ---------- 2. decide the real goal ----------
    double diff = (targetWeightKg > 0) ? targetWeightKg - weightKg : 0;   // positive means gain
    int realGoal = goal;
    if (goal == 3) {                                  // auto: decide from the target weight
        if (targetWeightKg <= 0 || std::fabs(diff) < 1.0) realGoal = 1;
        else realGoal = diff < 0 ? 0 : 2;
    } else if (targetWeightKg > 0 && std::fabs(diff) >= 1.0) {
        if ((goal == 0 && diff > 0) || (goal == 2 && diff < 0) ||
            (goal == 1 && std::fabs(diff) > 3)) {
            warns.push_back({"GOAL_CONFLICT",
                "Your goal and target weight point in different directions; the goal you picked was used."});
            confidence -= 25;
            diff = 0;                                 // ignore the conflicting target
        }
    }

    // ---------- 3. safety blocks ----------
    if (realGoal == 0 && bmi < 18.5) {
        blocked = true;
        warns.push_back({"UNDERWEIGHT_DIET",
            "Your BMI is under 18.5, so a calorie deficit is not safe. Talk to a doctor or dietitian."});
    }
    if (realGoal == 0 && age < 18) {
        blocked = true;
        warns.push_back({"MINOR_DIET",
            "Weight-loss calorie targets are not given under 18. Please talk to a doctor."});
    }
    if (blocked)
        return withWarnings(resultLine("BLOCKED", 0, "none", 0,0,0,0,0,0,0,0,0,0, bmi, 0), warns);

    // ---------- 4. BMR (resting energy) ----------
    double mifflin = 10.0 * weightKg + 6.25 * heightCm - 5.0 * age + (sex == 0 ? 5.0 : -161.0);
    double bmr = mifflin;
    std::string method = "mifflin-st-jeor";
    if (bodyFatPct > 0) {
        double lean = weightKg * (1.0 - bodyFatPct / 100.0);
        double katch = 370.0 + 21.6 * lean;
        double gap = std::fabs(katch - mifflin) / katch;
        if (gap > 0.15) {                             // the two formulas are far apart, so we mix them and lower the confidence
            bmr = 0.6 * katch + 0.4 * mifflin;
            method = "blend(katch-mcardle+mifflin)";
            warns.push_back({"FORMULAS_DISAGREE",
                "Body fat % and the height/weight formula disagree by " + num(gap * 100, 0) +
                "%. The body fat % may be off."});
            confidence -= 10;
        } else {
            bmr = katch;
            method = "katch-mcardle";
        }
    }

    // ---------- 5. activity multiplier (checked against real workouts) ----------
    static const double BASE[5]   = {1.2, 1.375, 1.55, 1.725, 1.9};
    static const double CENTER[5] = {0.0, 1.5,   3.5,  5.5,   6.5};   // typical workouts/week
    double mult = BASE[activity];
    double workoutGap = workoutsPerWeek - CENTER[activity];
    mult += clampD(0.025 * workoutGap, -0.12, 0.12);  // small change based on the real number of workouts
    mult = clampD(mult, 1.2, 1.95);
    if (std::fabs(workoutGap) >= 3.5) {
        warns.push_back({"ACTIVITY_MISMATCH",
            "Your activity level and workouts per week do not match well; the multiplier was adjusted."});
        confidence -= 15;
    }
    double tdee = bmr * mult;

    // ---------- 6. how fast (rate limits) ----------
    double maxLossPct = bmi >= 30 ? 1.0 : (bmi >= 25 ? 0.8 : 0.5);   // % of body weight / week
    double maxGainPct = 0.5;
    double rate = 0;                                  // kg per week, always positive
    bool tooFast = false;
    double wantedRate = 0;
    if (realGoal == 0) rate = weightKg * (bmi >= 25 ? 0.0075 : 0.005);   // default pace
    if (realGoal == 2) rate = weightKg * 0.003;

    if (realGoal != 1 && std::fabs(diff) >= 1.0 && daysToTarget > 0) {
        double wanted = std::fabs(diff) / (daysToTarget / 7.0);          // speed needed to reach the goal by the deadline
        double limit = weightKg * (realGoal == 0 ? maxLossPct : maxGainPct) / 100.0;
        if (wanted > limit) {
            rate = limit;
            adjusted = true;
            tooFast = true;
            wantedRate = wanted;
        } else if (wanted > 0) {
            rate = wanted;
        }
    }

    // ---------- 7. calories ----------
    double delta = rate * KCAL_PER_KG / 7.0;          // kcal per day
    double kcal = tdee;
    if (realGoal == 0) {
        delta = std::fmin(delta, std::fmin(0.25 * tdee, 1000.0));
        kcal = tdee - delta;
    } else if (realGoal == 2) {
        delta = std::fmin(delta, std::fmin(0.20 * tdee, 700.0));
        kcal = tdee + delta;
    } else {
        delta = 0;
    }
    double floorKcal = std::fmax(calorieFloor(sex), bmr * 0.9);
    if (kcal < floorKcal) {
        kcal = floorKcal;
        delta = tdee - kcal;
        adjusted = true;
        warns.push_back({"CALORIE_FLOOR",
            "Calories were raised to the safe minimum of " + num(floorKcal, 0) + " kcal."});
    }
    kcal = roundTo(kcal, 10);
    delta = std::fabs(tdee - kcal);
    double realRate = (realGoal == 1) ? 0 : delta * 7.0 / KCAL_PER_KG;   // the speed these calories really give
    double weeks = (realRate > 0.01 && std::fabs(diff) >= 1.0) ? std::fabs(diff) / realRate : 0;

    if (tooFast)
        warns.push_back({"GOAL_TOO_FAST",
            "That date needs " + num(wantedRate, 2) + " kg/week, which is not safe. Your plan is paced at " +
            num(realRate, 2) + " kg/week instead (about " + num(weeks, 0) + " weeks)."});

    // ---------- 8. macros ----------
    double ideal = 22.5 * (heightCm / 100.0) * (heightCm / 100.0);
    double refWeight = weightKg;                      // for heavy people we use a lower reference weight
    if (bodyFatPct <= 0 && bmi >= 30) refWeight = ideal + 0.25 * (weightKg - ideal);

    double protein;
    if (bodyFatPct > 0) {
        double lean = weightKg * (1.0 - bodyFatPct / 100.0);
        protein = lean * (realGoal == 0 ? 2.6 : 2.2);
    } else {
        protein = refWeight * (realGoal == 0 ? 2.2 : 1.8);
    }
    protein = clampD(protein, std::fmax(0.8 * refWeight, 50.0), 0.35 * kcal / 4.0);

    double fatFloor = std::fmax(0.6 * refWeight, 0.20 * kcal / 9.0);
    double fat = std::fmax((realGoal == 0 ? 0.25 : 0.27) * kcal / 9.0, fatFloor);
    double carbs = (kcal - 4.0 * protein - 9.0 * fat) / 4.0;
    double minCarbs = 0.20 * kcal / 4.0;
    if (carbs < minCarbs) {                           // not enough room for carbs: reduce fat first, then adjust protein
        fat = std::fmax(fatFloor, (kcal - 4.0 * protein - 4.0 * minCarbs) / 9.0);
        carbs = (kcal - 4.0 * protein - 9.0 * fat) / 4.0;
        if (carbs < minCarbs) {
            protein = std::fmax(1.6 * refWeight, (kcal - 9.0 * fat - 4.0 * minCarbs) / 4.0);
            carbs = (kcal - 4.0 * protein - 9.0 * fat) / 4.0;
        }
        if (carbs < 0.15 * kcal / 4.0) {
            warns.push_back({"MACROS_TIGHT", "Calories are very low for a balanced macro split."});
            confidence -= 10;
            if (carbs < 0) carbs = 0;
        }
    }
    protein = std::floor(protein + 0.5);
    fat = std::floor(fat + 0.5);
    carbs = std::floor(carbs + 0.5);

    // ---------- 9. water + sleep ----------
    double water = 33.0 * weightKg + (mult >= 1.725 ? 500 : (mult >= 1.55 ? 350 : 0));
    water = clampD(roundTo(water, 50), 1800, 4500);
    double sleep = age < 18 ? 9.0 : (age <= 64 ? 8.0 : 7.5);
    if (mult >= 1.725 && age >= 18) sleep += 0.5;     // hard training needs more recovery

    // ---------- 10. how much do we trust the formulas for this person? ----------
    if (age < 18) {
        confidence -= 35;
        warns.push_back({"YOUNG_AGE", "Under 18 the formulas are only rough; growth needs extra energy."});
    } else if (age > 75) {
        confidence -= 35;
        warns.push_back({"OLDER_AGE", "Over 75 the formulas are less reliable."});
    }
    if (bmi < 17.0 || bmi > 40.0) {
        confidence -= 30;
        warns.push_back({"EXTREME_BMI", "At a BMI of " + num(bmi, 1) + " the formulas are less reliable."});
    }
    if (bodyFatPct > 0 && (bodyFatPct < 6 || bodyFatPct > 50)) {
        confidence -= 20;
        warns.push_back({"EXTREME_BODYFAT", "That body fat % is at an extreme; the estimate is less certain."});
    }
    if (adjusted) confidence -= 5;
    confidence = (int)clampD(confidence, 0, 100);

    std::string status = confidence < 70 ? "UNRELIABLE" : (adjusted ? "ADJUSTED" : "OK");
    return withWarnings(resultLine(status, confidence, method, bmr, tdee, kcal, protein, carbs,
                                   fat, water, sleep, realRate, weeks, bmi, mult), warns);
}

std::string checkTargets(int sex, int age, double weightKg,
                         double kcal, double protein, double carbs, double fat) {
    std::string out;
    // lambda (a small function inside a function) that adds one E| line
    auto err = [&](const char* code, const std::string& text) { out += "E|" + std::string(code) + "|" + text + "\n"; };

    if (kcal <= 0 || protein < 0 || carbs < 0 || fat < 0 || weightKg <= 0) {
        err("NOT_POSITIVE", "Numbers must be positive.");
        return out;
    }
    if (kcal < calorieFloor(sex))
        err("LOW_KCAL", "Under " + num(calorieFloor(sex), 0) + " kcal is not a safe daily target.");
    if (kcal > 6000)
        err("HIGH_KCAL", "Over 6000 kcal is not a realistic daily target.");

    double fromMacros = 4.0 * protein + 4.0 * carbs + 9.0 * fat;
    if (std::fabs(fromMacros - kcal) > 0.10 * kcal)
        err("MACRO_MISMATCH", "Protein, carbs and fat add up to " + num(fromMacros, 0) +
            " kcal, not " + num(kcal, 0) + ".");
    if (protein < 0.8 * weightKg || protein > 3.5 * weightKg)
        err("PROTEIN_RANGE", "Protein of " + num(protein, 0) + " g is outside a sensible range for " +
            num(weightKg, 0) + " kg.");
    if (fat * 9.0 < 0.15 * kcal)
        err("FAT_LOW", "Fat is below 15% of calories.");
    if (age < 18 && kcal < 1800)
        err("YOUNG_LOW", "Too low for someone under 18.");
    return out;
}
