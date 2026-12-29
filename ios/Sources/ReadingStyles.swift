import WebKit

extension WebViewContainer {
    #if os(macOS)
    private static let touchLayout = false
    #else
    private static let touchLayout = true
    #endif

    static let readingStyles = WKUserScript(source: """
    (() => {
      const touch = \(touchLayout ? "true" : "false");
      const style = document.createElement('style');
      style.textContent = `
        html.dol-ios-apple-theme {
          color-scheme: dark;
          --reader-action: #3478e5;
          --reader-panel: color-mix(in srgb, var(--dol-text) 6%, var(--dol-bg));
          accent-color: var(--reader-action);
        }
        html.dol-ios-theme-light { color-scheme: light; --reader-panel: white; }
        html.dol-ios-apple-theme :is(#gameVersionDisplay, #gameVersionDisplay2) { display: none !important; }
        html.dol-ios-apple-theme #ui-dialog.open:has(#checkbox--verify) {
          position: fixed !important; inset: 0 !important; margin: auto !important;
          width: min(570px, 94vw) !important; height: fit-content !important;
          max-height: 92vh !important; overflow: auto !important;
          background: var(--reader-panel) !important; border-radius: 24px !important;
          padding: clamp(18px, 4vh, 34px); box-sizing: border-box;
        }
        #ui-dialog:has(#checkbox--verify) :is(#ui-dialog-titlebar, #ui-dialog-body) {
          background: transparent !important; border: 0 !important; padding: 0 !important;
          height: auto !important; max-height: none !important; overflow: visible !important;
          color: var(--dol-text); font: 400 14px/1.55 -apple-system;
        }
        #ui-dialog:has(#checkbox--verify) #ui-dialog-title {
          font: 650 23px/1.2 -apple-system; text-transform: none; margin: 0 0 18px;
          padding: 0; text-align: center; width: 100%;
        }
        #ui-dialog:has(#checkbox--verify) label { font-weight: 600; }
        html.dol-ios-apple-theme #ui-dialog:has(#checkbox--verify) button,
        html.dol-ios-apple-theme #settingsExit button.macro-button {
          background: var(--reader-action) !important; color: white !important;
          border-radius: 100px !important; border: 0 !important; min-height: 36px;
        }
        html.dol-ios-apple-theme #ui-dialog:has(#checkbox--verify:not(:checked)) button { opacity: 0.55; }
        html.dol-ios-apple-theme #story:has(#passage-start) {
          margin: 0 auto !important; padding: 24px 36px 56px !important;
          width: 100% !important; max-width: 820px !important;
        }
        #passage-start #canvasBanner { border-radius: 20px; overflow: hidden; margin-bottom: 18px; }
        #passage-start #canvasBanner canvas { display: block; }
        #passage-start { font: 400 14px/1.6 -apple-system; color: var(--dol-muted); }
        #passage-start #settingsStart { color: var(--dol-text); }
        #passage-start #startOptions { margin: 10px 0 20px; }
        #passage-start #startOptions hr { display: none; }
        #passage-start .containerStart { gap: 6px; margin-bottom: 8px; }
        html.dol-ios-apple-theme #startOptions .buttonSettings button {
          font-size: 14px; padding: 8px 5px; border: 0 !important; height: 100%;
        }
        html.dol-ios-apple-theme #startOptions .buttonStartSelected button {
          background: var(--reader-action) !important; color: white !important;
        }
        html.dol-ios-apple-theme :is(.settingsToggleItem,.solidBorderContainer.settings-container) {
          background: var(--reader-panel) !important; border: none !important;
          border-radius: 14px; padding: 16px; box-sizing: border-box;
        }
        html.dol-ios-apple-theme #passages :is(.settingsToggleItem,.settings-container) .gold.bold {
          color: var(--dol-text) !important;
        }
        html.dol-ios-apple-theme #passages hr { height: 1px; border: none; background: var(--dol-border); }
        html.dol-ios-apple-theme #passages input[type=text] {
          border: 1px solid var(--dol-border); border-radius: 8px; padding: 6px 10px;
          background: var(--reader-panel); color: var(--dol-text);
        }
        html.dol-ios-apple-theme.dol-ios-native-hud-active #passages {
          font-size: 1.0625rem; line-height: 1.62; max-width: none;
        }
        html.dol-ios-apple-theme.dol-ios-native-hud-active #passages a.link-internal {
          font-family: -apple-system; font-size: 0.95em; font-weight: 500;
        }
        html.dol-ios-apple-theme .passage > img.icon { width: 1.45em; height: 1.45em; object-fit: contain; }
        html.dol-ios-apple-theme #startBannerModLoaderGui {
          font: 500 11px -apple-system !important; color: var(--dol-muted) !important;
          border: none !important; background: var(--reader-panel);
          padding: 6px 12px; margin: 10px; width: auto !important; max-width: fit-content;
          border-radius: 16px; white-space: nowrap;
        }
        @media (max-width: 970px) {
          html.dol-ios-apple-theme #startBannerModLoaderGui { position: static !important; }
        }
        html.dol-ios-apple-theme.dol-ios-native-hud-active #story {
          padding: 16px 32px 42px !important;
        }
        html.dol-ios-apple-theme.dol-ios-native-hud-active :is(.customOverlay, #customOverlay):not(.hidden, [hidden]) {
          inset: 12px !important;
          max-height: calc(100% - 24px) !important;
          max-width: calc(100% - 24px) !important;
        }
        html:root.dol-ios-apple-theme.dol-ios-theme-dark { --dol-accent: #87baff; }
        html:root.dol-ios-apple-theme.dol-ios-theme-oled { --dol-accent: #87baff; }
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
        html:has(#dol-launch):not(.dol-info) #ui-bar { visibility: hidden !important; pointer-events: none !important; }
        html.dol-info:has(#dol-launch) #ui-bar {
          position: fixed !important; inset: 8px 12px auto auto !important;
          width: min(320px, 92vw); height: auto; max-height: calc(100vh - 20px);
          overflow-y: auto; border-radius: 20px; border: 1px solid var(--dol-border);
          background: var(--reader-panel) !important; box-shadow: 0 10px 45px #0005;
          font: 14px -apple-system; transform: none !important;
        }
        html.dol-info:has(#dol-launch) #ui-bar-tray { display: none; }
        html.dol-info:has(#dol-launch) #ui-bar-body { height: auto; padding: 16px; }
        html.dol-info:has(#dol-launch) #ui-bar .gold { color: var(--dol-muted) !important; }
        html.dol-info:has(#dol-launch) #ui-bar a { color: var(--dol-accent); }
        html:has(#dol-launch):not(.dol-info) #ui-bar * { visibility: hidden !important; }
        html.dol-ios-apple-theme #dol-back {
          background: none !important; color: var(--dol-accent) !important; border: none !important;
          font-size: 14px; padding: 8px 0; margin: 10px 0; scroll-margin-top: 12px;
        }
        #dol-launch:not([hidden]) ~ #settingsStart { display: none; }
        #dol-launch:not([hidden]) {
          display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px;
          margin: 26px auto; max-width: 390px;
        }
        html.dol-ios-apple-theme #dol-launch button {
          border-radius: 24px !important; font: 600 15px -apple-system;
          padding: 12px; color: var(--dol-text) !important; cursor: pointer;
        }
        html.dol-ios-apple-theme #dol-launch button:first-child {
          background: var(--reader-action) !important; color: white !important;
        }
        html.dol-ios-apple-theme #dol-launch button:hover { filter: brightness(1.18); }
        html.dol-ios-apple-theme #dol-launch button:nth-child(n+3) {
          border-color: transparent !important; color: var(--dol-accent) !important;
          background: transparent !important; font-size: 14px;
        }
        #passage-start:has(#dol-launch:not([hidden])) {
          padding-top: max(0px, (100vh - 620px)/2); text-align: center; text-wrap: pretty;
        }
        html.dol-ios-apple-theme #passage-start #settingsStart { scroll-margin-top: 24px; }
        html:has(#dol-launch) #customOverlayContainer {
          position: fixed !important; inset: 0 !important; width: 100% !important; height: 100% !important;
        }
        html.dol-ios-apple-theme #customOverlayContainer #customOverlay:not(.hidden,[hidden]) {
          inset: 12px !important; margin: auto !important; width: min(920px, 96%) !important;
          max-width: calc(100% - 24px) !important; max-height: calc(100% - 24px) !important;
          height: auto !important; border-radius: 20px !important; overflow: hidden !important;
          background: var(--dol-bg) !important; color: var(--dol-text) !important;
        }
        html.dol-ios-apple-theme #customOverlay #customOverlayContent {
          border: 0 !important; padding: 6px 22px 26px !important;
          background: transparent !important; line-height: 1.55; color: var(--dol-text);
          overflow: auto !important; min-height: 0; font-family: -apple-system;
        }
        html.dol-ios-apple-theme #customOverlayContent :is(.characteristic-box,.relation-box,.trait) {
          border: 1px solid var(--dol-border); background: var(--reader-panel);
          border-radius: 12px; padding: 12px; box-sizing: border-box;
        }
        html.dol-ios-apple-theme #customOverlayContent .traitList { border: none; }
        html.dol-ios-apple-theme #customOverlayContent .traitHeading {
          font: 600 18px -apple-system; border: none; padding-block: 10px;
        }
        html.dol-ios-apple-theme #customOverlayContent .foldoutHeader {
          display: inline-block; padding-block: 6px; color: var(--dol-accent) !important;
        }
        html.dol-ios-apple-theme #customOverlayContent .foldoutToggle {
          color: var(--dol-muted); padding-inline: 5px;
        }
        html.dol-ios-apple-theme #ui-dialog.open:not(:has(#checkbox--verify)) {
          border-radius: 16px !important; overflow: auto; background: var(--reader-panel) !important;
        }
        html.dol-ios-apple-theme #ui-dialog.open:not(:has(#checkbox--verify)) :is(#ui-dialog-body,#ui-dialog-titlebar) {
          font-family: -apple-system; background: var(--reader-panel) !important;
          color: var(--dol-text); border: none; padding: 12px;
        }
        html.dol-ios-apple-theme #customOverlay #customOverlayTitle {
          border: 0 !important; background: var(--reader-panel) !important;
          font: 600 15px -apple-system; padding: 6px 12px; height: auto;
          box-sizing: border-box;
        }
        html.dol-ios-apple-theme #customOverlay #overlayTabs {
          display: flex; align-items: center; gap: 4px; border: 0 !important;
          margin-inline: 28px; width: calc(100% - 56px) !important; max-width: calc(100% - 56px);
          overflow-x: auto; overflow-y: hidden; background: transparent !important;
        }
        html.dol-ios-apple-theme #customOverlay #overlayTabs button {
          width: auto !important; flex: 0 0 auto; padding: 6px 14px; border-radius: 20px !important;
          border: none !important; color: var(--dol-text) !important; font: 500 14px -apple-system; min-width: 0; white-space: nowrap;
        }
        @media (max-width: 700px) {
          html.dol-ios-apple-theme #customOverlay #overlayTabs {
            flex-wrap: wrap; height: auto !important; max-height: 6rem; overflow-y: auto; scrollbar-width: thin;
          }
          html.dol-ios-apple-theme #customOverlay #overlayTabs button {
            padding: 5px 8px; min-width: 0 !important; font-size: 13px;
          }
        }
        html.dol-ios-apple-theme #customOverlay #overlayTabs button.tab-selected {
          background: var(--dol-accent-soft) !important; color: var(--dol-accent) !important;
        }
        html.dol-ios-apple-theme #customOverlay .feat {
          border-color: var(--dol-border); background: var(--reader-panel);
          border-radius: 12px; overflow: hidden; margin-block: 3px;
        }
        html.dol-ios-apple-theme #customOverlay .featImage { border: none; }
        html.dol-ios-apple-theme #customOverlay .savesListRow {
          padding-block: 5px; border-color: var(--dol-border);
        }
        html.dol-ios-apple-theme #customOverlay .savesListRow button {
          font-size: 13px; padding: 4px 9px; margin-inline: 2px;
        }
        html.dol-ios-apple-theme #customOverlay .deleteButton { color: #ed6566 !important; }
        html.dol-ios-apple-theme #passages .settingsHeader {
          background: transparent; text-align: start; font: 600 18px -apple-system;
          border: none; margin-top: 10px; padding: 8px 0;
        }
        html.dol-ios-apple-theme #passages .settingsHeader .gold { color: var(--dol-text) !important; }
        @media (prefers-reduced-motion: reduce) {
          html.dol-ios-apple-theme :is(a.link-internal, button, .passage) {
            transition: none !important;
            animation: none !important;
          }
        }
      `;
      if (touch) style.textContent += `
        html.dol-ios-apple-theme.dol-ios-ipad-reading.dol-ios-native-hud-active #passages { max-width: 43rem !important; }
        html:root.dol-ios-apple-theme #story:has(#passage-start) {
          padding: 16px clamp(16px, 4vw, 32px) 32px !important;
        }
        #passage-start:has(#dol-launch:not([hidden])) { padding-top: max(0px, (100vh - 540px)/2); }
        #passage-start #canvasBanner { border-radius: 16px; }
        html.dol-ios-apple-theme #dol-launch button { min-height: 48px; font-size: 16px; }
        html.dol-ios-apple-theme #dol-back { min-height: 44px; font-size: 16px; }
        html.dol-ios-apple-theme #customOverlay #customOverlayContent { padding: 8px 14px 26px !important; }
        html.dol-ios-apple-theme #customOverlay #overlayTabs button {
          min-height: 40px; padding: 6px 10px; font-size: 14px;
        }
        html.dol-ios-apple-theme #customOverlay .savesListRow button { min-height: 36px; }
        html.dol-ios-apple-theme.dol-ios-native-hud-active #story {
          padding: 16px clamp(16px, 4vw, 40px) 32px !important;
        }
        html.dol-ios-apple-theme.dol-ios-native-hud-active #passages {
          font-size: 1.05rem; line-height: 1.65; margin-inline: auto;
        }
        html.dol-ios-apple-theme.dol-ios-native-hud-active #passages a.link-internal {
          display: inline-block; min-height: 36px; line-height: 1.45; padding-block: 6px;
        }
        html.dol-ios-apple-theme.dol-ios-native-hud-active #customOverlayContainer #customOverlay:not(.hidden,[hidden]) {
          inset: 10px 6px 6px !important;
          max-height: calc(100% - 16px) !important;
          max-width: calc(100% - 12px) !important;
        }
        html.dol-ios-start-bar-active #customOverlayContainer #customOverlay:not(.hidden,[hidden]) {
          inset: 6px !important; max-width: calc(100% - 12px) !important;
          max-height: calc(100% - 12px) !important;
        }
        html.dol-ios-menu-open #startBannerModLoaderGui { visibility: hidden; }
        @media (max-width: 540px) {
          #passage-start .containerStart { flex-wrap: wrap; }
          #passage-start .containerStart .buttonSettings { flex: 1 1 41%; min-width: 0; }
          #startOptions .containerStart:has(#startSelectionDefault) {
            display: grid !important; grid-template-columns: repeat(3, minmax(0, 1fr));
          }
          #startOptions .containerStart:has(#startSelectionDefault) .buttonSettings { width: auto !important; }
          #startOptions .buttonSettings button { overflow-wrap: anywhere; }
          html.dol-ios-apple-theme #startOptions .buttonSettings button { min-height: 44px; }
          html.dol-ios-apple-theme #ui-dialog.open:has(#checkbox--verify) { padding: 20px; }
          html.dol-ios-apple-theme #ui-dialog:has(#checkbox--verify) button { min-height: 46px; }
          #dol-launch:not([hidden]) { grid-template-columns: 1fr; margin-block: 20px; }
        }
      `;
      document.head.appendChild(style);
      // Leave SugarCube's controls in place so mods and save handlers retain their listeners.
      function prepareStart() {
        if (touch) {
          const enabled = window.__dolNativeUIRequested && document.documentElement.classList.contains('dol-ios-apple-theme');
          style.disabled = !enabled;
          if (!enabled) {
            document.getElementById('dol-launch')?.remove();
            document.getElementById('dol-back')?.remove();
            return;
          }
        }
        const setup = document.querySelector('#passage-start #settingsStart');
        const bar = document.querySelector('#ui-bar');
        if (!setup || !bar || document.getElementById('dol-launch') ||
            typeof window.__dolOpenOverlayByKey !== 'function' ||
            !document.querySelector('#startCaption button')) return;
        const nav = document.createElement('nav');
        nav.id = 'dol-launch';
        nav.className = 'no-numberify';
        const add = (text, action) => {
          const button = document.createElement('button');
          button.type = 'button';
          button.textContent = text;
          button.onclick = action;
          nav.append(button);
        };
        const chinese = document.getElementById('startCaption').textContent.includes('存档');
        add(chinese ? '新游戏' : 'New Game', () => {
          nav.hidden = true;
          const back = document.createElement('button');
          back.textContent = chinese ? '‹  主菜单' : '‹  Main Menu';
          back.id = 'dol-back';
          back.className = 'no-numberify';
          back.onclick = () => {
            back.remove();
            nav.hidden = false;
            window.scrollTo(0,0);
            nav.firstElementChild.focus({preventScroll:true});
          };
          nav.after(back);
          back.scrollIntoView({block:'start'});
          setup.querySelector('button')?.focus({preventScroll:true});
        });
        for (const [label, key] of [[chinese ? '读取存档' : 'Load Game', 'saves'],
                                    [chinese ? '选项' : 'Options', 'options'],
                                    [chinese ? '成就' : 'Feats', 'feats']]) {
          if (touch && key !== 'saves') continue;
          add(label, () => window.__dolOpenOverlayByKey(key));
        }
        setup.before(nav);
      }
      window.__dolGameInfo = () => {
        const bar = document.querySelector('#ui-bar');
        if (!document.getElementById('dol-launch')) return window.__dolToggleSidebar?.();
        if (bar?.classList.contains('stowed')) document.querySelector('#ui-bar-toggle')?.click();
        document.documentElement.classList.toggle('dol-info');
      };
      document.addEventListener('click', event => {
        if (!event.target.closest('#ui-bar') || event.target.closest('#ui-bar-toggle, #startCaption button'))
          document.documentElement.classList.remove('dol-info');
      }, true);
      document.addEventListener('keydown', event => {
        if (event.key === 'Escape') document.documentElement.classList.remove('dol-info');
      });
      new MutationObserver(prepareStart).observe(document.documentElement, {attributes:true, attributeFilter:['class']});
      prepareStart();
    })();
    """, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
}
