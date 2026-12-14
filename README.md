# Commons Diversified Uploader (macOS)

A native macOS app for sports photographers who contribute to
[Wikimedia Commons](https://commons.wikimedia.org/). It reads jersey numbers
and jersey colours from match photos, maps them to players through the team
rosters on Wikipedia/Wikidata, proposes the matching Commons categories and
uploads the reviewed photos.

This is a community project. It is not affiliated with or endorsed by the
Wikimedia Foundation.

## How it works

1. **Match** – pick the photo folder and the two teams (Wikidata search) and
   mark each team's jersey colours for that game.
2. **Rosters** – number → player tables are read from the roster template on
   Turkish/English Wikipedia; each player is resolved to a Wikidata item and
   its Commons category (P373). Everything is editable.
3. **Analysis** – every photo is read locally with
   [Florence-2](https://huggingface.co/onnx-community/Florence-2-base-ft)
   running on ONNX Runtime (whole frame plus overlapping tiles). No photo
   leaves the computer during analysis.
4. **Review** – detected players, file name and categories are shown per
   photo and can be corrected.
5. **Upload** – chunked upload to Commons with `{{Information}}`, licence and
   categories. An interrupted upload continues where it stopped.

Details of the upload step:

- **Structured data** – besides "depicts" (P180) for the recognised players,
  each file gets inception (P571), coordinates of the point of view (P1259),
  source "original creation by uploader" (P7482), creator (P170), copyright
  status (P6216) and licence (P275).
- **Location privacy** – an option removes the GPS position from the uploaded
  copy without recompressing the image; the page and the structured data then
  carry no location either. The files in the folder are never changed.
- **HEIC/HEIF** – Commons does not accept these formats, so such photos are
  converted to JPEG for upload.

Project state is stored next to the photos in `commons-yukleme.json`, in the
same format the Windows app uses.

## Building

Requirements: macOS 14+, Xcode 16+, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
scripts/fetch-onnxruntime.sh   # ONNX Runtime from the official NuGet package
cd Packages/UploaderCore && swift test
```

```sh
xcodegen generate && open CommonsDiversifiedUploader.xcodeproj
```

The model (about 1 GB) is downloaded from Hugging Face on first use.

## Repository layout

- `Packages/UploaderCore` – analysis, roster, matching and Commons client
  (Swift package with unit tests and a `cdu-cli` development tool)
- `App` – SwiftUI application
- `scripts` – build helpers

## Contributing

Commit messages follow the
[Wikimedia commit message guidelines](https://www.mediawiki.org/wiki/Gerrit/Commit_message_guidelines).

## Localisation

The interface is available in Turkish (source language) and English. The
keys are the Turkish strings; translations live in `App/en.lproj` and in
`Packages/UploaderCore/Sources/UploaderCore/Resources/en.lproj`.

## Privacy

The app talks only to Wikimedia sites (Commons, Wikidata, Wikipedia) and, once,
to Hugging Face to download the model. Photos are analysed on the device.
The usage telemetry built into the official ONNX Runtime binaries is switched
off before the runtime starts.

## License

[Apache License 2.0](LICENSE)
