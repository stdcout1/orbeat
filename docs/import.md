# Import an m2m song

Use music you have permission to play. Zip the files of a WAV m2m package,
not the source recording or the surrounding project. For example:

```sh
(cd package && zip -r /tmp/track.zip manifest.json song.json audio.wav maps)
```

The game stores imports locally in `user://songs/`. A private room can relay
an import if the host has sharing rights, opts in and approves the requesting
pilot. Everyone who downloads can keep a copy. Public matchmaking never
transfers files. Browser storage belongs to the site and browser profile. Private browsing, quota limits or clearing site data may
prevent persistence. Keep the original ZIP.

Choose **Play → + Import**. Open **Maps**, type part of a title, then use the
arrows and **Enter** to select it. **Esc** goes back. The unfiltered list
starts with Dawnline. Importing the same ZIP again reuses its directory.

Each nonempty four-lane `full.<tier>` map is a separate choice. The preview
counts one tap per playable group, not one per row. Its star number combines
70% average taps per second and 30% peak taps per second over two seconds
(or the whole song if shorter). It's not capped at five. It doesn't rate
steering. Two tiers can have identical tap times and the same rating.

The instrument maps supply flight cues. Repacking the same
files doesn't change a course key; editing the manifest (even its formatting),
changing a checked file or choosing another map does.

## Sharing a map

**Keep private** and Esc leave the import on this device. Choose **Share
publicly** to confirm you have permission to distribute all maps, metadata
and audio in this import. That starts the upload. Nothing else publishes
a song, including hosting a private race. A server can disable the library
without affecting local play.

Open **Library** to browse public maps. Type to filter the current page.
Choose a row to download and save the package or use your verified copy.
The original upload contains all difficulties. Downloading never republishes
a song. If an upload loses its connection, check the library before retrying
by importing again. Cancellation after sending all bytes may not undo it.

An identical manifest can skip the upload. Otherwise, even a near duplicate
must transfer for validation. For byte-identical audio and the same playable
map IDs, the server matches notes once per lane within 12 ms. Each difficulty
must match at least 92% of the longer chart. Concentrated or repeating edits
can keep a version separate. This compares note starts, not hold lengths,
titles or musical similarity. A re-encoded WAV counts as different. Public
validation also rejects source paths and unsupported metadata. A rejected
upload leaves your local import intact.

## Accepted input

- A single-disk ZIP32, stored or deflated, without encryption or an archive
  comment. Up to 80 MiB and 96 entries, at the root or inside one plain folder.
- `manifest.json`, `song.json`, `audio.wav` and `maps/<id>.json` only. Lowercase
  ASCII map names use letters, digits, dots, underscores and hyphens.
  `preview.html` and `audio.wav.import` are skipped, never extracted. Do not
  include scripts, resources, `world.cfg`, stems, pitch files or OS metadata.
- m2m-beatmap 1.x with SHA-256 in `manifest.files` for every song, audio and map
  file. Up to 2 MiB per document and 12 MiB total (including skipped files).
  Checksums detect mismatches; they don't authenticate the author.
- Canonical m2m RIFF WAV: 16-bit PCM, mono or stereo, 8–96 kHz, `fmt ` followed
  by `data` with no extra chunks. Up to 64 MiB and ten minutes. Re-encoding the
  WAV separately will break the checksums or timing.
- Increasing tempo anchors within the song, 10–600 BPM. Up to 10,000 notes per
  map and 60,000 in total, no more than 64 per second per map. Playable notes on
  the same lane must not overlap. The whole package is checked before publishing;
  any invalid map rejects the import.

## Menu integration

Add a `SongLibrary` node and connect `imported(entry)`, `import_failed(reason)`
and `import_canceled()` before calling `pick_import()` directly from a button press.
Native uses `FileDialog`; web uses a browser file input via `JavaScriptBridge`.
Selection is asynchronous; validation runs on the main thread. `import_zip(path)`
is the synchronous alternative and returns an `Entry` or `null` without signals.

`list_songs()` returns `Array[SongLibrary.Entry]` with `title`, `package_dir`
and `map_ids`. `load_course(entry.package_dir, map_id)` returns a `SongLibrary.Course`
with `title`, `package_dir`, `map_id`, `chart`, `package`, `stream` and `key`, or
`null`. Show `last_error` on failure. Use plain text for titles and errors and
never point the world's config loader at an import directory.

Use `course.stream`, **not** `load(course.package.audio_path)`. Raw user PCM
never goes through the resource loader. The bundled WAV uses Godot's remap;
only the bundled web build may substitute `audio.ogg` if present. The original
manifest still identifies the source WAV. `course.key` is the lowercase SHA-256
of `"race4:" + hex_sha256(manifest.json bytes) + ":" + map_id` in UTF-8. Bump the
prefix for incompatible race rules. Compare the whole key, not the title,
filename or local path.
