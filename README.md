# VisionMate 2.0 — AI-Powered Assistive Navigation & Accessibility Platform

> **"See Beyond • Live Independently"**

VisionMate 2.0 is an accessibility-first, modular mobile application built with Flutter, Dart, Riverpod, and Clean Architecture. Designed specifically for blind and visually impaired individuals, VisionMate empowers users to understand their physical surroundings, read text, identify Indian currency notes, and navigate with spoken guidance and tactile haptic feedback.

---

## 🏛 System Architecture Overview

VisionMate 2.0 implements Clean Architecture separated into 6 horizontal tiers and cross-cutting services:

```
┌────────────────────────────────────────────────────────────────────────┐
│                   1. USER INTERFACE LAYER (Flutter UI)                 │
│  Home Dashboard • Voice Assistant Modal • Viewfinder • Route Guidance  │
├────────────────────────────────────────────────────────────────────────┤
│                   2. APPLICATION & STATE LAYER (Riverpod)              │
│  UnifiedVoiceController • ThemeNotifier • LocaleNotifier • GoRouter    │
├────────────────────────────────────────────────────────────────────────┤
│                   3. AI / ML SERVICES LAYER (Inference)                │
│  Scene Description • ML Kit OCR • INR Currency Model • Object Detector │
├────────────────────────────────────────────────────────────────────────┤
│                   4. DATA & LOCAL STORAGE LAYER                        │
│  PreferencesService • HistoryRepository • SavedPlacesRepository        │
├────────────────────────────────────────────────────────────────────────┤
│                   5. DEVICE CAPABILITIES LAYER                         │
│  Microphone (STT) • Audio Output (TTS) • Camera • Haptic Engine • GPS  │
├────────────────────────────────────────────────────────────────────────┤
│                   6. CROSS-CUTTING SERVICES                            │
│  Accessibility (TalkBack/VoiceOver) • Multilingual (EN/HI/MR) • Safety │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 🚀 Implemented Features (Phase 1 through Phase 5)

1. **Spoken First-Run Setup**: On first launch, the app guides users by voice in Marathi, Hindi or English through language choice, permissions (camera, microphone, location) and the free Gemini API key. The same setup can be replayed from Settings → Setup Guide.
2. **Voice-First Hero Interface**: Large primary target (`>76dp`) for immediate tap-to-talk voice interactions.
3. **Unified Voice Coordinator**: Coordinates speech recognition (STT), text-to-speech (TTS), and tactile pulses without audio overlapping or audio-feedback loops.
4. **Tactile Haptic Engine**: 10 distinct vibration profiles for turn directions, obstacle warnings, confirmation, and emergency status.
5. **Natural Command NLP Router**: Maps recognized English, Hindi, and Marathi commands to structured application actions with confidence gating.
6. **AI Vision & Perception Subsystems**:
   - 📸 **Describe Surroundings**: Scene description & obstacle awareness with concise and detailed modes.
   - 📍 **Navigate to a Place**: Turn-by-turn walking guidance with GPS accuracy checks and haptic turn cues (left vs right vs arrival).
   - 📄 **Read Text (OCR)**: Scans documents, signboards, labels with audio playback controls (play/pause/stop/repeat).
   - 💵 **Identify Currency**: Un-faked Indian Rupee (₹) banknote classification pipeline with confidence scores and disclaimer.
   - 📦 **Identify an Object**: Identifies obstacles, doors, vehicles, people, and furniture with relative position descriptions ("on your left", "ahead").
   - 💬 **Image Question Answering**: Ask questions like "What is on the table?" or "What color is this?" with spoken answers.
   - 🆘 **Emergency Assistance (SOS)**: Prominent emergency workflow with live GPS coordinates dispatch to saved emergency contacts.
7. **Multi-Language Support**: Complete localization for **English (EN)**, **Hindi (HI)**, and **Marathi (MR)**.
8. **Accessibility Standards**: WCAG 2.1 AAA high-contrast theme, minimum 48–64dp touch targets, semantic labels, screen-reader reading order, and non-visual alternatives.
9. **Data Persistence & Privacy**: Local storage with SharedPreferences for activity history (auto-pruned to 50 items) and saved places.

---

## 🛠 Local Setup & Running

### Prerequisites
- Flutter SDK 3.47+ & Dart SDK 3.13+
- Android Studio / Xcode for mobile deployment
- Physical Android/iOS device recommended for testing vibration motors and microphone hardware.

### Quick Commands

```bash
# 1. Fetch dependencies
flutter pub get

# 2. Run static analysis (0 errors, 0 warnings)
dart analyze

# 3. Run automated test suite (96 unit & widget tests)
flutter test

# 4. Launch app on connected device / emulator
flutter run
```

---

## 🧪 Automated Tests

The test suite has **96 unit & widget tests** in `test/`. CI runs them with `flutter test` on every pull request.
