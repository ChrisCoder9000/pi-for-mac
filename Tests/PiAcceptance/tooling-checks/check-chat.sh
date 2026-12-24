#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
if [[ -f "$d/../../../scripts/harness-cracore.sh" ]]; then
    cd "$d/../../.."
else
    cd "$d/../../pi"
fi
export HOME="$(mktemp -d "$d/chat.XXXXXX")"
trap 'rm -rf "$HOME"' EXIT
export CFFIXED_USER_HOME="$HOME" CRA_DATA_DIR="$HOME" PI_DATA_DIR="$HOME" TMPDIR="$HOME/"
source scripts/harness-cracore.sh
{
cat "$d/Chat.in"
sed -n '/^    func fetchSearchSuggestions(/,/^    }$/p' Sources/Cra/Services/SuggestionEngine.swift
echo '}'
echo 'extension Command {'
sed -n '/^    private var piQuestion:/,/^    }$/p; /^    private func listPiQuestion(/,/^    }$/p; /^    private func reviewPiQuestion(/,/^    }$/p; /^    func update(query newQuery:/,/^    }$/p; /^    private func reviewChatGPT(/,/^    }$/p; /^    func openScoped(to site:/,/^    }$/p; /^    func enterScope()/,/^    }$/p' Sources/Cra/UI/CommandBar/CommandBarController.swift
sed -n '/^    func newChatGPTMessage()/,/^    }$/p' Sources/Cra/UI/Windows/MainWindowController+CommandBar.swift
echo '}'
} >"$HOME/Chat.swift"
# Require a substitute for the only possible URL session in this harness.
sed 's/\bURLSession\b/RecordedSession/g; s/URLSession =/RecordedSession =/g; s/return URLSession(/return RecordedSession(/g' Sources/Cra/Services/SearchSuggestions.swift > "$HOME/Requests.swift"
grep -q 'return RecordedSession(' "$HOME/Requests.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" Sources/Cra/Services/PiSearchReview.swift Sources/Cra/Services/PiAIProvider.swift "$HOME/Chat.swift" "$HOME/Requests.swift" -o "$HOME/t"
"$HOME/t"
