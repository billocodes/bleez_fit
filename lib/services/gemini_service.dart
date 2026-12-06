import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'prefs_service.dart';

class GeminiParseResult {
  final String description;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final String? note; // e.g. low-confidence warning from the model

  GeminiParseResult({
    required this.description,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    this.note,
  });
}

class GeminiException implements Exception {
  final String message;
  GeminiException(this.message);
  @override
  String toString() => message;
}

class GeminiService {
  /// Technical details go to the debug console only, never to the user.
  static void _log(String what, [Object? detail]) {
    if (kDebugMode) debugPrint('[AI] $what${detail != null ? ': $detail' : ''}');
  }

  static const _networkMsg =
      "Couldn't reach the AI service. Check your connection and try again.";

  /// Turns an HTTP status into a short, human message.
  static String _friendlyStatus(int code) {
    if (code == 429) {
      return 'The AI service is busy right now. Please try again in a minute.';
    }
    if (code >= 500) {
      return 'The AI service is having trouble. Please try again later.';
    }
    return "Couldn't get an answer from the AI. Please try again.";
  }

  // Groq (free tier, OpenAI-compatible API).
  static const _model = 'openai/gpt-oss-120b'; // text
  static const _visionModel =
      'qwen/qwen3.8-27b'; // image + text
  static const _endpoint = 'https://bleez-proxy.bleez-app.workers.dev';

  static const _systemPrompt = '''
You are a nutrition estimation assistant inside a food-logging app.
Given a description of a meal (as text and/or a photo), identify the food(s)
and estimate total nutrition for the ENTIRE portion shown/described.

Respond with ONLY a raw JSON object, no markdown fences, no commentary, in
exactly this shape:
{
  "description": "short human-readable summary of what was logged",
  "calories": <number, kcal>,
  "protein_g": <number>,
  "carbs_g": <number>,
  "fat_g": <number>,
  "note": "<optional short note if the estimate is very uncertain, else empty string>"
}
Use your best real-world estimate for portion sizes if not specified. Never
return prose outside the JSON object.
''';

  Future<GeminiParseResult> parseText(String text) async {
    final body = {
      "model": _model,
      "temperature": 0.2,
      "response_format": {"type": "json_object"},
      "messages": [
        {"role": "system", "content": _systemPrompt},
        {"role": "user", "content": "Meal description: $text"}
      ]
    };
    return _callAndParse(body);
  }

  Future<GeminiParseResult> parseImage(Uint8List imageBytes,
      {String? extraText, String mimeType = 'image/jpeg'}) async {
    final base64Image = base64Encode(imageBytes);
    final promptText = extraText == null || extraText.isEmpty
        ? "Estimate the meal shown in the photo."
        : "Estimate the meal shown in the photo. Extra context from the user: $extraText";
    final body = {
      "model": _visionModel,
      "temperature": 0.2,
      "response_format": {"type": "json_object"},
      "messages": [
        {"role": "system", "content": _systemPrompt},
        {
          "role": "user",
          "content": [
            {"type": "text", "text": promptText},
            {
              "type": "image_url",
              "image_url": {"url": "data:$mimeType;base64,$base64Image"}
            }
          ]
        }
      ]
    };
    return _callAndParse(body);
  }

  /// Asks the AI for daily calorie / macro targets. ONLY call this after the
  /// user agreed to send their body details (see CalorieService).
  /// Returns the raw JSON object the model produced.
  Future<Map<String, dynamic>> suggestTargetsJson(String profileText) async {
    const system = '''
You are a careful sports-nutrition assistant inside a fitness app.
From the person's details, work out safe daily calorie and macro targets.
Never suggest fewer than 1500 kcal (men) or 1200 kcal (women). Protein must be
between 0.8 and 3.5 g per kg of body weight. Protein*4 + carbs*4 + fat*9 must
equal calories within 5%.
Respond with ONLY a raw JSON object in exactly this shape:
{"calories": <number>, "protein_g": <number>, "carbs_g": <number>,
 "fat_g": <number>, "water_ml": <number>, "sleep_hours": <number>,
 "notes": "<one or two short sentences>"}
''';
    final raw = await _postForContent({
      "model": _model,
      "temperature": 0.2,
      "response_format": {"type": "json_object"},
      "messages": [
        {"role": "system", "content": system},
        {"role": "user", "content": profileText},
      ]
    });
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      throw GeminiException("Couldn't read the AI answer. Please try again.");
    }
  }

  /// Sends one chat request and returns the message text (fences stripped).
  Future<String> _postForContent(Map<String, dynamic> body) async {
    final uri = Uri.parse(_endpoint);
    http.Response resp;
    try {
      resp = await http
          .post(uri,
          headers: {
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body))
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      _log('network error', e);
      throw GeminiException(_networkMsg);
    }
    if (resp.statusCode != 200) {
      _log('HTTP ${resp.statusCode}');
      throw GeminiException(_friendlyStatus(resp.statusCode));
    }
    final Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    } catch (e) {
      _log('bad response body', e);
      throw GeminiException("Couldn't read the AI answer. Please try again.");
    }
    final choices = decoded['choices'] as List?;
    if (choices == null || choices.isEmpty) {
      throw GeminiException('The AI had no answer for that. Please try again.');
    }
    return (choices.first['message']?['content'] as String? ?? '')
        .replaceAll(RegExp(r'^```json'), '')
        .replaceAll(RegExp(r'^```'), '')
        .replaceAll(RegExp(r'```$'), '')
        .trim();
  }

  Future<GeminiParseResult> _callAndParse(Map<String, dynamic> body) async {
    final uri = Uri.parse(_endpoint);
    http.Response resp;
    try {
      resp = await http
          .post(uri,
          headers: {
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body))
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      _log('network error', e);
      throw GeminiException(_networkMsg);
    }

    if (resp.statusCode != 200) {
      _log('HTTP ${resp.statusCode}', resp.body);
      throw GeminiException(_friendlyStatus(resp.statusCode));
    }

    final Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    } catch (e) {
      _log('bad response body', e);
      throw GeminiException("Couldn't read the AI answer. Please try again.");
    }
    final choices = decoded['choices'] as List?;
    if (choices == null || choices.isEmpty) {
      throw GeminiException('The AI had no answer for that. Please try again.');
    }
    String raw = (choices.first['message']?['content'] as String? ?? '').trim();
    if (raw.isEmpty) {
      throw GeminiException('The AI had no answer for that. Please try again.');
    }
    // Strip markdown code fences if the model added them anyway.
    raw = raw
        .replaceAll(RegExp(r'^```json'), '')
        .replaceAll(RegExp(r'^```'), '')
        .replaceAll(RegExp(r'```$'), '')
        .trim();

    Map<String, dynamic> json;
    try {
      json = jsonDecode(raw) as Map<String, dynamic>;
    } catch (e) {
      _log('unparseable nutrition JSON', e);
      throw GeminiException(
          "Couldn't work out the nutrition for that. Try describing it differently.");
    }

    return GeminiParseResult(
      description: json['description'] as String? ?? 'Logged food',
      calories: (json['calories'] as num?)?.toDouble() ?? 0,
      proteinG: (json['protein_g'] as num?)?.toDouble() ?? 0,
      carbsG: (json['carbs_g'] as num?)?.toDouble() ?? 0,
      fatG: (json['fat_g'] as num?)?.toDouble() ?? 0,
      note: (json['note'] as String?)?.isEmpty ?? true
          ? null
          : json['note'] as String,
    );
  }
}