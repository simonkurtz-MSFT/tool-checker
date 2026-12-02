# Capturing README images

The README images are rendered from an actual Tool Checker terminal session, not
handwritten example output. [`capture-readme.py`](capture-readme.py) launches the
unchanged `tool-checker.ps1` in a Windows pseudoterminal, interprets its ANSI output,
and rasterizes the recorded terminal cells to PNG using Windows console fonts.
No browser or HTML mock terminal is involved.

## Prerequisites

- PowerShell 7 on `PATH` as `pwsh.exe`.
- Python 3.11 or later with `venv` and pip.
- Windows Consolas and Segoe UI Symbol fonts.
- Internet access and the development tools you want inventoried.

The capture dependencies, including pyte's `wcwidth` dependency, are pinned in
[`capture-requirements.txt`](capture-requirements.txt) for reproducibility.
They are documentation-only; Tool Checker itself does not require Python.

## Reproduce the captures

Run from the repository root in PowerShell:

```powershell
python -m venv "$env:TEMP\tool-checker-capture-venv"
& "$env:TEMP\tool-checker-capture-venv\Scripts\python.exe" -m pip install -r ./docs/capture-requirements.txt
& "$env:TEMP\tool-checker-capture-venv\Scripts\python.exe" ./docs/capture-readme.py
```

To review new images without replacing the checked-in assets, supply
`--output <directory>` to the capture script.

The helper:

1. Creates a temporary directory and passes a nonexistent `capture.env` path with
   `-EnvFile`, leaving the repository's `.env` untouched.
2. Records the version banner and actual first-run setup menu.
3. Sends Enter at the setup prompt to select all enabled catalog tools. The
   application itself creates the temporary environment file from `.env.example`.
4. Records a live progress frame after at least one check completes while another
   is still running.
5. Records the real inventory summary and action menu, then sends `0` to exit.
6. Renders the PNGs and removes the temporary environment directory.

It never passes `-Force` or selects install, update, or registry alignment actions.
Checks query real local tools and remote release sources. They are not mocked.
The action menu includes the details option even when no updates are available.
If a required stage is missing, the helper reports an error rather than
manufacturing output.

## Assets and framing

| Asset | Recorded stage |
| --- | --- |
| [Setup](assets/tool-checker-setup.png) | Version banner and first-run selection prompt. |
| [Parallel checks](assets/tool-checker-execution.png) | Banner, startup diagnostics, registry metadata, and live parallel progress; the already pictured setup menu is omitted. |
| [Summary](assets/tool-checker-summary.png) | Banner, inventory table, release eligibility, and summary notices. |
| [Action menu](assets/tool-checker-post-execution-summary.png) | Banner and approval menu; the legacy filename is retained, but this image does **not** claim an update or repair was executed. |

The banner is copied from the same recorded screen for context in cropped views.
Text, tool versions, release ages, durations, and available commands are not edited.
ANSI colors are mapped to the terminal palette; font rasterization is not a
pixel-for-pixel screenshot of the VS Code terminal window.

The helper writes its raw ANSI recording to
`$env:TEMP\tool-checker-readme-recording.ansi` and prints the capture timestamp.
That recording stays local because it can include machine-specific paths and
registry diagnostics. Do not commit credentials or private registry endpoints.

The current images were captured from **2.12.0 on November 25, 2026**, selecting
all 21 enabled tools with registry policy left unset. The configured public npm
proxy was used for metadata. The action menu was exited with `0`; no installs,
updates, duplicate cleanup, or registry repairs were performed.
Versions, release ages, actions, and timings are recorded results, not assertions
about today's releases.

## Before publishing

- [ ] Verify `./tool-checker.ps1 -Version` matches the release named in the README.
- [ ] Inspect every image for clipping, missing glyphs, credentials, and private URLs.
- [ ] Confirm versions, timings, and results originate from the recording.
- [ ] Update the README release, capture date, captions, and alt text as needed.
- [ ] Keep captions honest about whether any machine-changing actions occurred.
- [ ] Verify README image paths and documentation links resolve.
