# Yuna

An iOS AI companion app: you talk to a 3D anime avatar by voice or text, and she answers with a synthesized voice, lip sync, facial expressions and animations.

## Architecture

| Part | Tech |
|---|---|
| `ios/` | SwiftUI app that embeds Unity as a library (UnityFramework), on-device speech recognition with barge-in, StoreKit 2 subscriptions, Control Center widget |
| `unity/YunaUnity/` | Avatar scene: Addressables-loaded avatars and rooms, blend-shape facial expressions through a Playables job, uLipSync lip sync, MagicaCloth, TTS playback bridge |
| `ios/Yuna/Yuna/Supporting Files/Backend/` | Node.js/Express API (Docker on AWS ECS + DynamoDB) and an earlier Cloudflare Worker version |

## Highlights

- Voice loop with soft/hard silence windows, pre-roll buffering and energy + zero-crossing barge-in so the user can interrupt the avatar while it speaks
- Gemini for chat with persona settings and long-term user memory, grounded web search and YouTube search actions
- Pluggable TTS providers (ElevenLabs, OpenAI, Gemini, Cartesia, Inworld) streamed to Unity
- Server-verified subscriptions with daily voice/text credits per plan

## Notes

API keys and secrets are read from environment variables and are not part of this repository.
Paid Unity asset packages are excluded via `.gitignore`.
