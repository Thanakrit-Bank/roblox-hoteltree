# Save Preview Gate — UX notes for the before/after panel

Source: Zoukei Kaede (M2-UX, card wmu87w1nqd), delivered in chat 2026-09-19. Filed by Shino for Souta (M1/M2 build).

1. **Side-by-side layout** — default 1100×760 window shows two equal-width cards, "Before" left, "After" right, one vertical gutter, 50/50 focus, no overlap.
2. **Summary line** — directly above the cards, full width. Bold "X parts changed", then the model name (e.g. "Bedroom + Lighting") in muted secondary text.
3. **History strip** — horizontal row of thumbnails at the very bottom. Chronological, newest on the right. Selecting a thumbnail updates both cards immediately to that round.
4. **Empty state** — no rounds yet: centred "No saved history yet", dimmed placeholder area where the cards would be.
5. **Narrow (420px)** — vertical stack: Before on top half, After on bottom half, each card scrolls if content overflows. Summary line stays pinned at top; history strip becomes a horizontal slider.
6. **Prohibited controls** — NO "Save", "Publish", "Apply" or "Sync" buttons anywhere. Visual comparison + history navigation only.

Build note (Shino): item 5 must be verified with a real 420px viewport (`page.setViewportSize`), not a cropped wider render — same rule as the Health Board card. Assert `scrollWidth <= 420`.
