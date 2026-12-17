# Motion & Implementation Plans

- **Master Roadmap**: [`000-master-roadmap.md`](./000-master-roadmap.md) (Product, Growth, Workflow, Scalability, and Localization Roadmap for 100k+ Month-1 Installs)

## Animation Audit Plans (`/improve-animations`)

| # | Title | Severity | Category | Status |
|---|---|---|---|---|
| [001](./001-motion-tokens-and-easeout.md) | Replace `Curves.easeIn`, unify `AppMotion` tokens, and calibrate press/entrance timing | HIGH | Easing & duration / Cohesion | DONE |
| [002](./002-reduced-motion-and-idle-tickers.md) | Gate `Pressable` and repeating `AnimationController` tickers behind `disableAnimationsOf` | HIGH | Accessibility / Performance | DONE |
| [003](./003-authored-transitions-and-delight.md) | Polish `_ResultHero` scale-and-fade entrance and animate Slate card expand/collapse | MEDIUM | Physicality & origin / Missed opportunities | DONE |

### Recommended Execution Order
1. `001-motion-tokens-and-easeout.md` — establishes `AppMotion` tokens in `lib/core/theme/tokens.dart` so `002` and `003` reference them cleanly.
2. `002-reduced-motion-and-idle-tickers.md` — stops idle `Repeat` ticker leaks on reduced-motion devices and adds opacity-only `Pressable` feedback.
3. `003-authored-transitions-and-delight.md` — eliminates `_ResultHero` low-scale pop and Studio option-card teleporting.
