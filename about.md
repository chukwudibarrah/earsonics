# About earsonics

earsonics is a native app for Apple TV, iPhone, iPad and Mac for listening to your own music library, through a Subsonic-compatible server you host yourself. Play it on the big screen, take it with you (with downloads for when you're offline), use it in the car with CarPlay, or keep it playing on your Mac while you work.

## Why it exists

Most music apps assume you want someone else's catalogue and someone else's subscription. earsonics assumes the opposite: you already have a library — ripped CDs, purchased files, a lifetime of downloads — sitting on a server you run (Navidrome, Airsonic, Gonic, or anything else that speaks the Subsonic API), and you just want a good way to play it on your Apple TV, iPhone, iPad or Mac. No account, no subscription, no telemetry, no algorithmic feed you didn't ask for. You point it at your server, and it plays your music.

## What it is (and isn't)

- It **is** a client. It renders and plays whatever your Subsonic server serves it — nothing more.
- It **is not** a music source, a streaming service, or a store. earsonics does not host, index, license, or distribute any music itself.
- It **is not** affiliated with, endorsed by, or connected to the Subsonic project, Navidrome, Airsonic, Apple, or any streaming service. "Subsonic" refers to the open API standard the app speaks, not a company relationship.
- Everything the app does — libraries, playback, artwork, playlists, caching — depends entirely on the server you configure it against and what you've chosen to put on it.

## Who's responsible for what

You are responsible for the server you connect earsonics to and the content on it, including making sure you have the rights to whatever you store there and stream through it. earsonics itself is just the player. See [`terms-and-conditions.md`](terms-and-conditions.md) for the full terms.

## Tech

Built with SwiftUI for tvOS, iOS, iPadOS and macOS. The Apple TV app, the iPhone and iPad app and the Mac app share the same core, talking to your server over the [Subsonic REST API](http://www.subsonic.org/pages/api.jsp). No backend of its own, no analytics, no third-party SDKs — see the [privacy policy](privacy-policy.md) for exactly what's stored and sent. Source is available under the MIT license — see [`LICENSE`](LICENSE) — and contributions are welcome (see the [README](README.md#contributing)).

## How it's built

earsonics is built with AI, and you should know that before you use it.

- **[Chukwudi Barrah](https://github.com/chukwudibarrah)** decides what earsonics does, tries it on real devices with a real server, and releases it.
- **[Claude](https://claude.com/claude-code)**, Anthropic's AI model, writes most of the code, along with the automated tests and much of the documentation. Commits it worked on usually name it as a co-author.
- **It's all public.** The source, the tests and the full history are in [this repository](https://github.com/chukwudibarrah/earsonics), so you can check any of it yourself.

That's about how the app is made. There is no AI model inside earsonics, and the app sends nothing to Anthropic. earsonics isn't affiliated with or endorsed by Anthropic.

## What's next

The roadmap for upcoming versions is in [`Roadmap.md`](Roadmap.md).

## Author

Made and maintained by [Chukwudi Barrah](https://github.com/chukwudibarrah), with most of the code written by Claude (see [How it's built](#how-its-built)).
