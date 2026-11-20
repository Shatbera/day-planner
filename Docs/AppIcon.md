# App icon

The icon is a simple timeline mark: a vertical spine and three rounded time blocks. Warm ivory on deep navy follows the planner's existing palette, with no text, calendar date, or decorative effects to depend on a trend.

## Integration

- Canonical artwork: `DayPlanner/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.
- Export: 1024 × 1024, opaque RGB PNG. iOS supplies the corner mask.
- Default and dark appearances deliberately share the same artwork. No custom tinted image is supplied; the system handles tinting.
- The app target selects `AppIcon` in both Debug and Release.
- No runtime UI or behavior changes.

## Creation

Created with the built-in image-generation tool, then exported to the required icon size with the macOS image utility. The source generations remain outside the repository; the final production bitmap is included in the asset catalog.

### Initial generation prompt

```text
Use case: logo-brand
Asset type: final production iPhone app icon for a calm, focused daily planner named Day Planner.
Primary request: Create one timeless, beautifully proportioned, instantly readable geometric app icon. The app's signature is a vertical timeline of planned time blocks, not goals or gamification.
Composition: a single centered, bold timeline glyph occupying roughly 56% of the square width and 56% of its height, with generous optical breathing room. The glyph consists of one thick vertical round-ended spine on the left and exactly three substantial horizontal round-ended blocks to its right, separated from the spine by a consistent small gap. The top and bottom blocks are the same shorter width; the middle block is slightly longer, so the overall silhouette subtly suggests a capital D / a shaped day. Make the mark feel like one coherent, expertly designed identity, not a checklist or a tiny app screenshot. Horizontal blocks should be thick enough to remain clear at 32 pixels.
Palette: full-bleed solid deep ink navy background (#070A27), all glyph elements warm ivory (#F6F4EB). Strictly two flat colors plus antialiasing. No blue accent.
Style: precise flat vector-like brand design, smooth curves, strong silhouette, calm and understated, inspired by enduring wayfinding and editorial typography rather than decorative tech branding.
Output: one 1024x1024 square icon image, perfectly front-facing, opaque background extending to all four square corners. iOS applies its own corner mask, so do NOT draw a rounded-square icon container.
Text: none.
Avoid: letters or words, dates, numerals, checkmarks, sun/weather imagery, clock hands, calendar rings, logos of existing apps, gradients, glow, texture, shadows, 3D, gloss, borders, mockups, device frames, contact sheets, multiple alternatives, transparent corners.
```

### Refinement prompt

The generated first image was the edit target.

```text
Use case: precise-object-edit.
Edit target: the provided Day Planner app icon.
Refine only its geometric precision and flat rendering. Preserve the exact concept, full-bleed deep navy square background, warm ivory glyph, overall placement, vertical spine, three bars, and short–long–short bar lengths. Make all THREE horizontal capsule bars EXACTLY the same thickness, with identical corner radii and equal vertical gaps. Make the vertical spine's width equal to that bar thickness, with rounded ends. Keep all three bar left edges perfectly aligned. Keep balanced optical centering and generous margins. The result should look like a professionally drawn vector identity: completely SOLID uniform navy (#070A27) and completely SOLID uniform ivory (#F6F4EB), smooth clean antialiased edges, absolutely NO grain, texture, lighting, shading, gradients or shadows. This is a final iOS app icon, not a photo or mockup. No text, no new elements, no border, no rounded outer square, no transparent pixels. One square image only.
```

