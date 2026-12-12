# Physical-device evidence record for issue #6

This record is intentionally not pre-filled with success claims. A row is
complete only after a person records the exact build, hardware, OS, steps, and
observed outcome below. Simulator and unsigned-build results are never a
substitute for these rows.

## Evidence fields

For every observed run:

- Commit SHA:
- Xcode/build number:
- Device model:
- iOS and assistive-technology version:
- Tester and date:
- Storage or network state:
- Steps:
- Observed outcome:
- Attachments or artifact link, if approved:

## Required acceptance matrix

| Area | iPhone | iPad | Status |
|---|---|---|---|
| VoiceOver focus, labels, and completed-versus-next-row speech | Not recorded | Not recorded | Outstanding |
| Accessibility text sizes and reflow; PDF/control panes do not overlap or hide actions | Not recorded | Not recorded | Outstanding |
| Contrast, non-color status, haptics, and Reduce Motion | Not recorded | Not recorded | Outstanding |
| Switch Control and hardware keyboard operation; gesture fallback | Not recorded | Not recorded | Outstanding |
| Lock, background/foreground, memory eviction, force termination, and relaunch | Not recorded | Not recorded | Outstanding |
| Notes, page/zoom, manual guide, piece selection, and row history survive relaunch | Not recorded | Not recorded | Outstanding |
| Local Files, third-party cloud provider, cancel, deny, offline retry, and corrupt PDFs | Not recorded | Not recorded | Outstanding |
| Near-limit PDF, storage pressure, export, and staged restore failure behavior | Not recorded | Not recorded | Outstanding |
| Airplane mode and normal offline use | Not recorded | Not recorded | Outstanding |

## Not applicable or unavailable evidence

When a required row cannot be executed, record the exact blocker rather than
marking it passed: missing signed build, unavailable hardware, unavailable
third-party provider, missing account/profile/permission, or equivalent. Do not
claim signing, App Store, TestFlight, or real-device success until those gates
have been observed.
