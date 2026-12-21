#pragma once

#include <algorithm>
#include <map>
#include <string>

namespace webview_all_windows {

// WebView2 fixes each scheme's TreatAsSecure flag at environment creation.
using CustomSchemePolicies = std::map<std::string, bool>;

inline bool CanReuseCustomSchemes(const CustomSchemePolicies &active,
                                  const CustomSchemePolicies &requested) {
  // Compare the full (name, flag) pairs, including an explicit false.
  return std::includes(active.begin(), active.end(), requested.begin(),
                       requested.end());
}

} // namespace webview_all_windows
