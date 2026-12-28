import WebKit

extension WebViewContainer {
    // The Mac toolbar lives outside the page, even when the reading column is narrow.
    static let desktopStyles = WKUserScript(source: """
    (() => {
      const style = document.createElement('style');
      style.textContent = `
        html.dol-ios-apple-theme.dol-ios-native-hud-active #story {
          padding: 26px 24px 42px !important;
        }
        html.dol-ios-apple-theme.dol-ios-native-hud-active :is(.customOverlay, #customOverlay):not(.hidden, [hidden]) {
          inset: 12px !important;
          max-height: calc(100% - 24px) !important;
          max-width: calc(100% - 24px) !important;
        }
        html:root.dol-ios-apple-theme.dol-ios-theme-dark { --dol-accent: #aba5ff; }
        html:root.dol-ios-apple-theme.dol-ios-theme-oled { --dol-accent: #aba5ff; }
        html.dol-ios-apple-theme a.link-internal:hover {
          background-color: var(--dol-accent-soft) !important;
          text-decoration: underline !important;
          text-underline-offset: 3px;
        }
        html.dol-ios-apple-theme button:enabled:hover {
          background-color: var(--dol-surface-2) !important;
        }
        html.dol-ios-apple-theme :is(a, button, input, select, textarea):focus-visible {
          outline: 2px solid var(--dol-accent) !important;
          outline-offset: 2px;
        }
        @media (prefers-reduced-motion: reduce) {
          html.dol-ios-apple-theme :is(a.link-internal, button, .passage) {
            transition: none !important;
            animation: none !important;
          }
        }
      `;
      document.head.appendChild(style);
    })();
    """, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
}
