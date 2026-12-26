#!/bin/bash
set -u
cd "$(dirname "$0")"
export CRA_APP="${CRA_APP:-$PWD/build/Pi.app}"
out="${OUT:-$PWD/build/pi-matrix}"
mkdir -p "$out"
steps=(developer-bar-address developer-bar-edit-in-place developer-extensions developer-row-boxes peek-swipe-back-closes pi-developer-persistence pi-zoom-isolation reset-zoom-pinch pi-finish-find pi-finish-two-windows external-route-space-window pi-recovery-panels pi-quote-preview pi-import-arc pi-import-dia pi-import-history pi-import-long bookmarks-file-import crest-import phi-import sidebar-folder-motion sidebar-navigation-press-motion pi-motion-overlays favorite-peek-badge-motion floating-sidebar-animations library-swipe-arc-pace pi-peek-swipe space-swipe-flick-slides swipe-between-spaces-off-wheel swipe-between-spaces-on-wheel theme-editor-glyph-motion pi-idle-motion local-first-run pi-sidebar-undo pi-reader-open pi-notes pi-notes-split arc-parity-actions arc-file-menu arc-tabs-menu arc-menus-appearance arc-theme-data arc-theme-data-focus-hover arc-import-split arc-import-stub-container arc-import-typed-addresses arc-import-whole-history profile-names profile-search-engine incognito-peek incognito-shift-click-stays-private incognito-reopen-closed-tab blank-window blank-window-profile auto-archive-toast archive-filter-one-reason library-archive-preview library-button-slides library-escape-closes peek-opening-page peek-backdrop split-add-open-tab split-add-archived-tab split-address-bar-over-pane split-divider-double-click command-bar-arc-type command-bar-edit-archived little-window-address little-window-back-button little-window-find little-window-devtools link-route favorites-shared-one-page pin-picked-tabs space-dock-many-spaces space-creation-switch space-gradient-axis tab-switcher-after-close tab-switcher-across-spaces-as-arc restored-tab-loads-fresh find-bar-arc-parts find-bar-tab-switch boost-editor boost-zap-wide boost-sliders easel-untitled easel-delete-closes easel-text-colour capture-editor-text capture-save-to-library export-data download-actions site-controls-settings-peek extensions-menu-icons restore-windows-off back-forward-menu view-source page-file-drop applescript-every-space settings-native-switches upload-picker pi-handoff pi-classic-settings settings-window settings-layout tabs-menu-states picked-tabs-menu sidebar-edge-drag sidebar-edge-double-click sidebar-hover-fade sidebar-slide sidebar-slide-live sidebar-toggle-lights-slide pi-sidebar-reduced mouse-buttons-switch-spaces new-space-swipe developer-bar-command-l developer-bar-on-navigation devtools-actions devtools-docked little-window-devtools-actions find-selection save-page-as-html peek-swipe-dismiss reader-mode reader-menu capture-pick portrait-capture easel-pinch-centred easel-capture-play boost-menu-actions boost-preview-off boost-canvas-switched-off zap-boost-size-outline close-walks-back favorite-close-walks-back close-command-click-opener sidebar-header-no-dead-space close-sidebar-above close-sidebar-order favorite-close-away favorite-close-keeps-page favorites-per-row folder-preview-split-row folder-preview-keys-wrap folder-preview-dismiss-on-swipe history-title-pushstate auto-archive-toast-off chatgpt-command-bar chatgpt-command-bar-off settings-shortcut-record settings-shortcut-hyper-key settings-shortcut-keys-accent settings-shortcut-ripple settings-max-reason theme-editor-navigation-dismiss theme-editor-swatch-fade theme-editor-swatch-pages peek-close-speed peek-expand-bounce peek-opens-with-bounce peek-reopen-keeps-history peek-escape-closes peek-origin-frame peek-exit-shortcut peek-bar-hover global-shortcut-any-layout home-page-new-private-window library-shortcut-toggle page-shared-tab-marks tab-row-share-hover tab-switcher-own-shortcut-shared page-watch sync-cloudkit-switch reopen-closed-tab-place command-click-list-order command-click-list-order-pinned space-swipe-haptics-on space-swipe-haptics-off pi-script-properties floating-sidebar-behind-stays-behind floating-sidebar-plus-menu-keeps floating-sidebar-reveal-on-time option-command-click-little-window-default option-command-click-little-window pinned-tab-shortcut shortcut-layout-and-use-both-toast shortcut-priority sidebar-row-fill-corners sidebar-drag-picked-tabs pi-menu-coverage pi-binding-personalization pi-welcome-empty pi-welcome-corrupt pi-welcome-cancel pi-welcome-complete pi-split-focus-website pi-split-focus-assigned pi-split-focus-cleared split-swap-panes spaces-menu-rows tab-menu-arc favorite-previews favorite-preview-appearance live-folder-fetch-status space-creation pinned-icon-double-click pinned-url-rows command-bar-replace-pin space-three-colours-overlay theme-editor-ticks appearance-every-space space-swipe-settle-no-jump space-swipe-flick-keeps-moving swipe-back pi-chooser-assigned pi-chooser-cleared pi-chooser-fresh pi-favorite-live pi-folder-11 pi-folder-4 pi-private-restart pi-shortcut-record-cleared pi-workspace-open boost-script-next-site boost-size-zooms-site command-bar-add-split-url command-bar-dedupe command-bar-empty-window command-bar-first-letter command-bar-ime-suggestions command-bar-late-suggestions command-bar-pin-to-folder command-bar-profile-scope command-bar-route command-bar-route-little-window command-bar-search-keywords downloads-tray-screenshots-need-media empty-window-card find-bar-closes-on-navigation find-bar-in-window-peek folder-menu-move-to folder-preview-closes-on-drag folder-preview-reveal library-media-follows-folder library-media-grid library-media-welcome library-restore-follows-routes library-restore-stays library-swipe-hidden-sidebar link-option-click-split little-window-history little-window-open-in-keeps-page little-window-open-in-menu little-window-profile-change-link live-folder-closed-request-pages live-folder-pr-card new-window-sidebar page-corners-one-radius page-menu-shows page-zoom-toast peek-card-bar-with-toolbar peek-escape-page-uses-it peek-expand-below-source peek-origin peek-per-tab peek-sidebar-address pinned-peek-keeps-referrer session-restore-no-duplicates sidebar-address-panel sidebar-empty-held-open sidebar-key-ring sidebar-pick-move-to sleep-tabs space-profiles split-drop-room-slides split-menu-arc split-pane-option-separate split-pinned-keeps-page tab-switcher-close-slides toolbar-full-url downloads-tray-folder-files library-search-and-filter link-preview-arc loading-bar-track-after-three-seconds link-route-toast filter-list-network-exceptions filter-page-scripts settings-close-shortcut-no-tab settings-close-shortcut settings-search applescript page-history-relaunch clear-site-data save-page-as-pdf devtools-handle devtools-close-tab permission-doubled-request incognito-space-profile incognito-window-no-blank-tab incognito-window-stays-dark new-folder-picked-tabs folder-per-window sidebar-option-drag-copy sidebar-reorder-haptics tab-row-button-hover sidebar-button-press-arc sidebar-drag-gap sidebar-drag-picked-stack sidebar-drag-rows-still tab-sleep-probe favorite-command-click favorite-double-click favorite-icons-on-pixels favorite-menu-close-tab favorite-duplicate split-focus-in-text-field tab-switcher-all-spaces tab-switcher-arrows tab-switcher-close-tab tab-switcher-close-split tab-switcher-per-window tab-switcher-quick-previews tab-switcher-pointer-keeps-keys space-dock-drag space-dock-drag-follows space-creation-narrow little-window-over-browser auto-archive-count-own-folder sidebar-address-opens-command-bar command-bar-no-recent-tabs clear-today-two-passes-undo clear-archive-asks pi-command-five pi-folder-filter pi-sleep-history)
steps+=(toolbar-pinned-extensions pi-extension-update pi-extension-future-version pi-extension-routed-popup)
if [ "$#" -gt 0 ]; then steps=("$@"); fi
for name in "${steps[@]}"; do
  [[ "$name" =~ ^[a-zA-Z0-9-]+$ && -f "Tests/Scenarios/$name.scenario" ]] || exit 2
done
# Focus and display-link observations need a quiet window server.
solo() {
  case "$1" in
      library-media-welcome|toolbar-pinned-extensions) return 0 ;;
      filter-page-scripts|folder-preview-split-row|pi-developer-persistence|little-window-over-browser|little-window-address|little-window-find|pi-classic-settings|settings-window|settings-layout|sidebar-slide-live|sidebar-toggle-lights-slide|pi-sidebar-reduced) return 0 ;;
  esac
  grep -q '^requires alone ' "Tests/Scenarios/$1.scenario"
}
check_one() {
    local name="$1"
    case "$name" in
      library-media-welcome|toolbar-pinned-extensions)
        # Compare with independently captured Pi fixtures. The original Cra
        # snapshots are checked separately against the very same render.
        if bash Tests/PiAcceptance/pi11-visual/run.sh "$name" >"$out/$name.log" 2>&1 &&
           grep -Fxq "PASS $name" "$out/$name.log"; then
            echo "PASS $name"
        else
            echo "FAIL $name"
            return 1
        fi
        return ;;
    esac
    ./test-local.sh "$name" >"$out/$name.log" 2>&1 || true
    if grep -q "^PASS $name$" "$out/$name.log"; then echo "PASS $name"; else echo "FAIL $name"; fi
}
lane() {
  local j name
  for ((j=$1; j<${#steps[@]}; j+=5)); do
    name="${steps[j]}"
    if ! solo "$name"; then check_one "$name"; fi
  done
}
lane 0 &
lane 1 &
lane 2 &
lane 3 &
lane 4 &
wait
for name in "${steps[@]}"; do if solo "$name"; then check_one "$name"; fi; done

for name in "${steps[@]}"; do grep -q "^PASS $name$" "$out/$name.log" || exit 1; done
