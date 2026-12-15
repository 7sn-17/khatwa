/// Presentation-only strings for the Azkar Lab demo.
///
/// Kept in `presentation/` on purpose: the banner belongs to the screen, and
/// importing the data layer for a UI string was the audit's layer violation.
/// The product's real strings will live in the app's ARB files once the feature
/// is designed; these are the lab's throwaway copy.
library;

/// The banner the demo UI shows above every screen.
const String kDemoDataNotice =
    'بيانات تجريبية — ليست أذكاراً حقيقية، ولا تُنشر ولا تُعتمد.';
