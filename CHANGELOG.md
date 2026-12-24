# Changelog

All notable changes to this project will be documented in this file.

## 0.11.4 - Unreleased

### Changed

- Esc with a preview up closes only the preview: the app underneath no longer gets the key too, which could leave full screen or close a dialog.
- A huge image no longer holds up the previews after it, and one you've already moved away from isn't decoded.
- The pages HoverEnhance loads out of sight, for Reddit galleries and some Letterboxd cards, no longer run other companies' ad and tracking scripts, and can't use WebRTC or AirPlay.
- Site lookups and requests to your YouTube account are no longer saved to disk, and what earlier versions saved is removed.
- SVG drawings no longer enlarge: a tiny one could freeze the app for minutes.
- With "Only links to known sites" on for other apps, a known site's link no longer falls back to an image from anywhere else.
- The air quality index from OpenWeatherMap, WeatherAPI.com, and Pirate Weather now counts ozone, not only particles.
- A card too tall for the space beside the cursor is drawn smaller, instead of losing its bottom, buttons and all.
- Scrolling an album shows which photo is coming if it takes a moment, and says so if it couldn't be loaded.
- Saving to a slow or sleeping disk no longer freezes the app.
- The network popup looks up the public address each time you're on a VPN, instead of showing the last server's for up to five minutes.
- Updated Sparkle, which installs updates, to 2.11.1.

### Fixed

- The loading spinner no longer gets stuck when there turns out to be nothing to preview.
- A click just before a preview would have appeared no longer brings it up afterwards.
- Closing an album's preview with a click or Esc stops the next photo's download.
- An audio file that claims an impossible sample rate no longer risks crashing the app when its Finder card shows.
- Finder cards show characters that hide or reverse text as codes in every detail, such as who signed an app, and catch more of them, such as line breaks and ones that take no room.
- Resting on a specially made folder in Finder no longer reaches out to a server its Git files name or link to.
- Finder cards show an audio file's real bit rate, instead of one a thousand times too high.
- An audio file with thousands of tags, or an app missing its main file, no longer freezes Finder cards.
- An app changed only in the part another kind of Mac runs no longer passes as its developer's.
- An app with a file HoverEnhance can't read says "files not checked", instead of "files changed since signing".
- VoiceOver says where a Finder card's links go, and which app each Quit button is for.
- Cookies from a site whose name only ends like Reddit's or Letterboxd's are no longer shared with lookups.
- A download cancelled at the moment it starts no longer leaves its preview waiting.
- Images and videos with old `http://` addresses preview again, over HTTPS, and so do those on a server at home with a name like `nas.lan`.
- A link to an image file on GitHub shows the image.
- A web page can no longer freeze the app with a very long Wikimedia address.
- Vimeo links to a showcase, album, event, or group no longer play an unrelated video.
- A deleted GitHub issue or RedGIFs video shows nothing instead of "Couldn't load a preview".
- A card that came back without its posters or other parts gets them on a later hover, instead of half an hour later.
- Pictures in Wikipedia articles appear sooner.
- The weather popup's air quality rating is no longer cut off.
- With OpenWeatherMap, the pressure trend no longer always says "Steady", the chance of rain says which hours it's for, and today no longer says "None" for rain nobody forecast.
- The weather popup no longer says there's no rain in the next hour when its forecast has only minutes left.
- Turning on US weather alerts shows them right away, and so does a place whose name couldn't be looked up at first.
- WeatherAPI.com forecasts no longer lose the day clocks change at midnight, or show negative daylight where the sun sets after it.
- A used-up AccuWeather allowance says so, instead of saying the service is unavailable.
- Trace amounts of rain say "<0.01 in" instead of "0.00 in".
- The network popup shows the right connection for a VPN on an IPv6-only network.
- VoiceOver reads the weather popup's rain chances and the network popup's speeds.
- Signing out of YouTube while it's still being checked no longer brings the account's name back.
- Clicking Subscribed twice in a row no longer cuts short the time to confirm.

## 0.11.3 - 12-14-2026

### Changed

- Key presses reach HoverEnhance only while a preview is up or loading, or a menu bar item's menu may be open, instead of whenever previews are on.
- Resting on a text field or document no longer reads its text, which only the inspector shows.

### Fixed

- A web page can no longer crash the app with an SVG image that claims an enormous size.
- A video or page that claims an impossible length no longer crashes the app when its time shows.
- Resting on a specially made app in Finder no longer freezes the app.
- In an album, copying or saving while a photo over the size limit waits for Load Anyway no longer copies or saves the photo before it.
- A loading spinner no longer appears after a click or Esc has closed a preview that was still loading.
- The Network popup's latency is measured correctly over HTTP/3, and shows after Try Again too.
- With OpenWeatherMap, today's high counts the temperature now, and today stays in the forecast after its last forecast hour.
- The Pressure tile no longer calls the pressure rising or falling from the small gap between a station's reading and the forecast.
- The weather popup's "Full forecast" link only opens AccuWeather's own site.
- A link to a deleted post, video, or Wikipedia page shows nothing instead of "Couldn't load a preview".
- An issue in a GitHub repository named "pull" shows as an issue, not a pull request.
- A Vimeo showcase link plays its video instead of the wrong one.
- A Git repository in the newer reftable format no longer shows "Branch .invalid" on its Finder card.
- Resting on an MP3 with an enormous tag no longer takes hundreds of megabytes of memory.
- After a file card's Quit button fails and you try again, the button no longer resets itself before you confirm.

## 0.11.2 - 12-07-2026

### Changed

- The About window's email link goes to contact@hoverenhance.com.

### Fixed

- A web page can no longer crash the app with a specially made image address.
- A GitHub issue with a very long or unusual description no longer holds up every other preview.
- A video file that claims an absurd length or frame rate no longer crashes the app when its Finder card shows.
- Previews come up faster in every app, most of all in Chrome and other Chromium browsers, after 0.11.1 slowed each look.
- Link previews come back in a Chromium browser that was too busy to answer when it first came to the front.
- A menu bar item's popup shows again after you close its menu with Return or Enter.
- Settings warns when another app already uses the pause shortcut you record, instead of saving one that may not work.
- Starting to record one shortcut stops recording any other, and closing Settings stops it too, so keys aren't swallowed or saved to the wrong action.
- Saving a picture the app can't identify keeps the address's extension only if it names a picture or video, so a file like run.command can't land in Downloads.
- Cards from Wikipedia and GitHub only load pictures from, and open links to, the web.
- When GitHub's hourly allowance for lookups runs out, GitHub links show that the lookup failed instead of showing nothing.
- Resting on several apps in a row in Finder no longer queues a signature check for each one, so the app you're on gets its check sooner and nothing keeps reading your disk after you move on.
- When the weather is set to your Mac's location and it can't be found, the popup says so and offers Try Again, instead of asking you to pick the setting you already chose.
- The Network popup shows your connection on an IPv6-only network instead of saying you're not connected.
- The Network popup no longer shows the last network's public IP after you join another whose router has the same address.
- The Network popup's copy checkmark clears after a moment, as a file card's does.
- When a weather provider says your lookups are used up or turns down your key, the popup waits a minute before asking again instead of spending more on every hover.

## 0.11.1 - 11-20-2026

### Fixed

- After a page scrolls or shifts, resting on a link in a Chrome-based browser previews that link instead of the one that was there before.

## 0.11.0 - 11-15-2026

### Added

- Resting on a member's name or avatar on Letterboxd shows their profile: bio, films watched, followers, and favorite films.
- A link to a film on IMDb or TMDB, on any website, shows the film's Letterboxd card.
- Links to a Letterboxd film's reviews, crew, and other pages show the film's card.
- A Letterboxd film's card says how many reviews it has.
- Letterboxd reviews keep their italics and bold.

### Changed

- A preview that couldn't load is tried again after a few seconds instead of a minute.
- The pictures on cards load without cookies for sites outside Settings → Sites, and within the image size limit, as previews do.
- Pages read in the background, such as Reddit galleries and some Letterboxd pages, no longer load their images, videos, and fonts, so they arrive sooner and contact fewer servers.

### Fixed

- A slow or busy browser no longer holds up the next preview after the cursor has moved on.
- A Letterboxd person or list card no longer waits on a poster that is slow to arrive.
- A Letterboxd link to a page that doesn't exist shows nothing instead of "Couldn't load a preview".

## 0.10.0 - 11-10-2026

### Added

- The last page of the welcome window offers to open HoverEnhance at login.
- Pausing or resuming previews with the shortcut says so in the corner of the screen.
- Save As… says when a video has finished saving, and when an image or video couldn't be saved.
- Signing in to Google can be cancelled while it waits for the browser.

### Changed

- HoverEnhance checks for updates automatically unless you turn that off under Settings → Advanced; earlier versions left it off without asking, so this update turns it on once.
- The menu shows the shortcut you recorded for pausing previews instead of ⌘E, which only worked while the menu was open.
- A GitHub link to a private repository, or to a page that isn't a repository, shows nothing instead of "Couldn't load a preview".
- When GitHub's hourly limit runs out, its cards pause until the limit resets instead of showing an error on every link.
- Restore Defaults under Settings → Finder asks before it resets anything.
- macOS says why when HoverEnhance needs access to the Desktop, Documents, or Downloads folders, other disks, or the local network.
- The copyright holder is Jesse Stilwell, and the app no longer says "All rights reserved", which didn't fit the MIT license.

### Fixed

- A photo whose exposure time is recorded as zero no longer crashes HoverEnhance when its file card appears.
- A Reddit gallery or Letterboxd page looked up within a minute of another no longer shows the other one's photos or review.
- A weather alert no longer disappears when the alert lookup fails, or stays after it has ended.
- Weather alerts load alongside the forecast instead of after it, so a slow alert lookup holds the popup up less.
- The weather popup says when it couldn't update instead of showing an old forecast as current.
- A slow weather provider is no longer reported as "No connection".
- The pressure trend no longer disappears in the second half of each hour.
- A video's remembered position is no longer lost when the cursor passes over it again briefly.
- Wikipedia articles with a slash in their title, such as AC/DC, get a card.
- The network popup no longer says the internet isn't answering when only the public address lookup failed.
- The startup disk's file card no longer lists nearly every running app as using it.
- Resting on one app after another in Finder no longer checks all their signatures at once.
- Saving a video over an existing file no longer deletes that file when the download can't be moved into place.
- Memory use no longer creeps up as more links are looked up.

## 0.9.1 - 10-26-2026

### Fixed

- File cards no longer appear in an app's installer window, where they got in the way of dragging the app to Applications.

## 0.9.0 - 10-23-2026

### Added

- Resting on a Letterboxd poster or film link shows a card with the poster, rating, director, runtime, tagline, and synopsis.
- Resting on a poster in Letterboxd's "New from friends", or any link to a review or diary entry, shows the member's stars, like, rewatch, date, and full review.
- Reviews marked as containing spoilers stay covered on their card until you click to show them.
- Resting on a link to a director, actor, or other person on Letterboxd shows their photo, bio, other roles, and best-known films.
- Resting on a link to a Letterboxd list shows its title, owner, size, notes, and first films.
- Letterboxd's boxd.it short links get the same cards, on any website.

### Changed

- With cards turned off under Settings → Previews, links that would get a card preview their images as they did before cards.

### Fixed

- A thumbnail whose link the browser hadn't finished setting up switches from its enlarged image to the card, post, or video the link leads to, instead of needing a second hover.

## 0.8.0 - 10-19-2026

### Added

- Resting on a link to a Wikipedia article shows a card with its picture, description, and opening lines.
- Resting on a link to a GitHub repository, issue, or pull request shows a card with its stars, state, labels, and changes.
- While a preview is up, ⌘C copies the image, a video's address, or a card's link, ⌘S saves the image or video, and ⇧⌘S asks where to save it; the keys can be changed under Settings → Previews.
- Images and videos have Copy, Save, and Save As buttons under them while the cursor is on them.
- Settings → Previews can choose the folder saves go to, instead of Downloads.

### Changed

- "Creator cards" under Settings → Previews is now "Cards", and covers the Wikipedia and GitHub cards too.

## 0.7.0 - 10-15-2026

### Added

- Previews are off on webmail, such as Gmail, Outlook, and iCloud Mail, so a link in an email can't tell its sender you read it; turn them back on under Settings → Sites.

### Changed

- The welcome window says that closing it before Accessibility access is on quits HoverEnhance.

### Fixed

- Images from sites other than the ones under Settings → Sites no longer get or keep cookies, so an image host can't use a cookie to follow you from site to site.
- A Finder card's "Signed by" names a developer only when Apple issued the certificate; anyone can make one with a real developer's name, so others say "Unverified certificate".
- Resting on a named pipe in Finder, such as one named like a zip file or inside a folder's .git, no longer stalls HoverEnhance.
- Links and images pointing at a few more forms of local network address, such as the ones VPN apps hand out and IPv4 addresses inside IPv6 ones, are left alone.
- Weather alert links from Pirate Weather open only web pages.
- A Git remote too malformed to read no longer shows the access token in it.
- Unsubscribing from a YouTube card works even when YouTube didn't say which subscription subscribing made.
- After signing out of YouTube or switching accounts, cards no longer show the previous account's subscriptions.
- Songs with very large artwork open their Finder preview without a pause.
- Settings says so when a weather provider's key can't be saved to the Keychain.

## 0.6.0 - 10-15-2026

### Added

- Rest on the Wi-Fi item in the menu bar to see your network at a glance: the connection, live download and upload speeds with the last minute charted, local and public IP addresses, router, DNS, internet provider, latency, and the Wi-Fi signal, noise, channel, rate, standard, and security.
- Click any address or name in the network popup to copy it.
- A new macOS tab in Settings turns the network popup on or off, and the public IP lookup from addr.fyi.

### Fixed

- Clicking the Weather item in the menu bar opens its menu without the forecast popup appearing over it.

## 0.5.0 - 10-12-2026

### Added

- Songs and videos in Finder previews have controls under them: play and pause, a scrubber with the time played and left, and mute.
- Click a Finder video, or a song's artwork, to play or pause it.
- On YouTube, resting on a video title shows the video first: its thumbnail and length, title, views, likes, upload date, category, and the start of its description, then who made it.
- YouTube channel cards show the channel's banner and its verified check.

### Changed

- YouTube cards look like YouTube, in its light or dark colors, with its rounded buttons and counts like "1.64M subscribers".
- A YouTube card's Subscribe button says Subscribe when you're signed out, as on YouTube, and opens Settings to sign in.
- Unsubscribing from a YouTube card takes a second click, on Unsubscribe after Subscribed.

### Fixed

- A YouTube, Vimeo, TikTok, or Twitch video rested on again picks up where it was, instead of stopping on a play button that did nothing when clicked.
- A video whose preview closed before it started plays on its own the next time.

## 0.4.0 - 10-12-2026

### Added

- Choose AccuWeather for the weather popup in Settings → Weather, with your own key, which needs a paid plan after a 14-day free trial.
- With AccuWeather, the weather popup shows today's pollen, how warm it feels in the shade, how today compares with yesterday, and a forecaster's summary of the days ahead.
- Turn the weather popup's pollen off in Settings → Weather.

### Changed

- The weather popup's hourly forecast says how many hours it covers, as AccuWeather's covers 12.

## 0.3.0 - 10-12-2026

### Added

- Rest on the Weather item in the menu bar for a full forecast under it: the next 24 hours, ten days, wind, humidity, pressure, UV, air quality, sun and moon, and alerts, from Open-Meteo or a provider you choose in Settings → Weather.
- Press Esc to close any preview.
- Set a shortcut in Settings → General to show or hide previews from any app.
- Skip previews on websites you choose, in Settings → Sites, or from the menu bar for the one you're on.
- A preview that couldn't load says so for a moment, instead of its spinner just vanishing.
- The welcome window warns when HoverEnhance is running from its disk image, where its access wouldn't last.
- The welcome window's last screen says how to zoom, step through albums, and change a video's volume.

### Changed

- Finder cards no longer count a Git repository's uncommitted changes: that meant running Git, which a downloaded repository could use to run its own commands.
- Open System Settings in the welcome window adds HoverEnhance to the Accessibility list, so you only switch it on.
- Pausing previews, quitting, or excluding Chrome or an Electron app switches off the accessibility mode HoverEnhance turned on there, so window managers like Rectangle stop animating its windows.
- Excluded apps, and apps that can't show previews, aren't looked into at all.
- The shortest hover delay is 50 ms.
- Load Anyway stops at 1 GB.

### Fixed

- Resting on a link made with an absurdly long video time or post number no longer crashes HoverEnhance.
- An image whose server claims an impossible size no longer crashes HoverEnhance.
- Links and images on a web page that point at your router, printer, or anything else on your local network no longer load, as browsers already refuse.
- Resting on a file that's only in iCloud, or in Dropbox and the like, no longer downloads it.
- An image too large to decode safely is skipped instead of stalling HoverEnhance, and an animation with huge frames shows as a still.
- A video player in a preview can no longer turn itself into some other web page.
- Finder cards show invisible characters in names and paths as codes, so a fake ".pdf" that's really an app can't pass for a document.
- A Finder card's "Signed by" checks every file the signature covers, and says when an app was changed since, or was too big to check in time.
- Cut, copy, paste, and undo work in Settings' text fields, such as the YouTube client ID and secret.
- Previews in other apps no longer stop for good when they need a key and previews appear except while holding it.
- Pressing ⌘ or another modifier no longer counts as the activation key.
- Switching Spaces closes the preview.
- A preview whose site doesn't answer gives up after about 10 seconds instead of a minute.
- HoverEnhance asks the browser about a resting cursor less often, and not at all while previews wait for a key you aren't holding.
- Large images download faster, album photos aren't downloaded twice, and a link that just failed isn't fetched again right away.
- A paused video player frees its memory a few minutes after its preview closes.
- Multi-page TIFFs and icon files show their largest picture.

## 0.2.0 - 10-11-2026

### Added

- Scroll on the notch under the cursor to change a video's volume, shown on a rocker beside it; scroll on the video to move through it.
- In Finder, images, videos, and audio show large, with their details beside or below.
- Songs in Finder show their artwork and play at a click, or right away if you turn that on.
- Songs and videos in Finder show what their own tags say: title, artist, album, album artist, composer, genre, year, track, and disc, and when and with what a video was recorded.
- Finder cards show a video's frame rate and HDR, and the sample rate and channels of its sound.
- Multi-photo posts in Instagram's feed open as an album at the photo you're on, to scroll through without the arrows.

### Changed

- Scrolling on a video moves it 2 seconds a step, wheel or trackpad alike, and Settings → Video can change that.
- The menu starts with the app's version.

### Fixed

- No preview pops up over a video the page is already playing, as on Instagram, or over an image it already shows large.
- Instagram albums no longer show as one photo after the cursor passes over them while they load.
- Previews come up more reliably when the cursor stops on a page still filling in, as just after scrolling.
- Clearing the image cache in Settings shows the new size right away.

## 0.1.1 - 10-11-2026

### Fixed

- A behind-the-scenes fix; nothing changes in how HoverEnhance works.

## 0.1.0 - 10-11-2026

### Added

- Rest on an image or image link in your browser to see it full size, and scroll through galleries and multi-photo posts.
- Videos from Reddit, X, Bluesky, Instagram, Streamable, and Imgur play in the preview; YouTube, Vimeo, TikTok, and Twitch play in their own players.
- On YouTube, rest on a video title or channel name to see its creator, and subscribe once you sign in.
- In Finder, rest on a file or folder to see its path, details, and which apps are using it.
- Images over your download limit show their size first, with Load Anyway.
- Links in apps other than browsers load nothing unless you allow it, with options to skip email apps, stick to known sites, or wait for a key.
- A welcome window walks you through turning on Accessibility access.
- HoverEnhance updates itself.
