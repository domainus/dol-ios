import WebKit

extension WebViewContainer {
    // The Mac toolbar lives outside the page, even when the reading column is narrow.
    static let desktopStyles = WKUserScript(source: """
    (() => {
      const style = document.createElement('style');
      style.textContent = `
        html.dol-ios-apple-theme {
          color-scheme: dark;
          --mac-action: #3478e5;
          --mac-panel: color-mix(in srgb, var(--dol-text) 6%, var(--dol-bg));
          accent-color: var(--mac-action);
        }
        html.dol-ios-theme-light { color-scheme: light; --mac-panel: white; }
        html.dol-ios-apple-theme :is(#gameVersionDisplay, #gameVersionDisplay2) { display: none !important; }
        html.dol-ios-apple-theme #ui-dialog.open:has(#checkbox--verify) {
          position: fixed !important; inset: 0 !important; margin: auto !important;
          width: min(570px, 94vw) !important; height: fit-content !important;
          max-height: 92vh !important; overflow: auto !important;
          background: var(--mac-panel) !important; border-radius: 24px !important;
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
          background: var(--mac-action) !important; color: white !important;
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
          background: var(--mac-action) !important; color: white !important;
        }
        html.dol-ios-apple-theme :is(.settingsToggleItem,.solidBorderContainer.settings-container) {
          background: var(--mac-panel) !important; border: none !important;
          border-radius: 14px; padding: 16px; box-sizing: border-box;
        }
        html.dol-ios-apple-theme #passages :is(.settingsToggleItem,.settings-container) .gold.bold {
          color: var(--dol-text) !important;
        }
        html.dol-ios-apple-theme #passages hr { height: 1px; border: none; background: var(--dol-border); }
        html.dol-ios-apple-theme #passages input[type=text] {
          border: 1px solid var(--dol-border); border-radius: 8px; padding: 6px 10px;
          background: var(--mac-panel); color: var(--dol-text);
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
          border: none !important; background: var(--mac-panel);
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
        html:has(#mac-start):not(.mac-info) #ui-bar { visibility: hidden !important; pointer-events: none !important; }
        html.mac-info:has(#mac-start) #ui-bar {
          position: fixed !important; inset: 8px 12px auto auto !important;
          width: min(320px, 92vw); height: auto; max-height: calc(100vh - 20px);
          overflow-y: auto; border-radius: 20px; border: 1px solid var(--dol-border);
          background: var(--mac-panel) !important; box-shadow: 0 10px 45px #0005;
          font: 14px -apple-system; transform: none !important;
        }
        html.mac-info:has(#mac-start) #ui-bar-tray { display: none; }
        html.mac-info:has(#mac-start) #ui-bar-body { height: auto; padding: 16px; }
        html.mac-info:has(#mac-start) #ui-bar .gold { color: var(--dol-muted) !important; }
        html.mac-info:has(#mac-start) #ui-bar a { color: var(--dol-accent); }
        html:has(#mac-start):not(.mac-info) #ui-bar * { visibility: hidden !important; }
        html.dol-ios-apple-theme #mac-back {
          background: none !important; color: var(--dol-accent) !important; border: none !important;
          font-size: 14px; padding: 8px 0; margin: 10px 0; scroll-margin-top: 12px;
        }
        #mac-start:not([hidden]) ~ #settingsStart { display: none; }
        #mac-start:not([hidden]) {
          display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px;
          margin: 26px auto; max-width: 390px;
        }
        html.dol-ios-apple-theme #mac-start button {
          border-radius: 24px !important; font: 600 15px -apple-system;
          padding: 12px; color: var(--dol-text) !important; cursor: pointer;
        }
        html.dol-ios-apple-theme #mac-start button:first-child {
          background: var(--mac-action) !important; color: white !important;
        }
        html.dol-ios-apple-theme #mac-start button:hover { filter: brightness(1.18); }
        html.dol-ios-apple-theme #mac-start button:nth-child(n+3) {
          border-color: transparent !important; color: var(--dol-accent) !important;
          background: transparent !important; font-size: 14px;
        }
        #passage-start:has(#mac-start:not([hidden])) {
          padding-top: max(0px, (100vh - 620px)/2); text-align: center; text-wrap: pretty;
        }
        html.dol-ios-apple-theme #passage-start #settingsStart { scroll-margin-top: 24px; }
        html:has(#mac-start) #customOverlayContainer {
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
          border: 1px solid var(--dol-border); background: var(--mac-panel);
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
          border-radius: 16px !important; overflow: auto; background: var(--mac-panel) !important;
        }
        html.dol-ios-apple-theme #ui-dialog.open:not(:has(#checkbox--verify)) :is(#ui-dialog-body,#ui-dialog-titlebar) {
          font-family: -apple-system; background: var(--mac-panel) !important;
          color: var(--dol-text); border: none; padding: 12px;
        }
        html.dol-ios-apple-theme #customOverlay #customOverlayTitle {
          border: 0 !important; background: var(--mac-panel) !important;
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
          border-color: var(--dol-border); background: var(--mac-panel);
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
      document.head.appendChild(style);
      // Leave SugarCube's controls in place so mods and save handlers retain their listeners.
      function prepareStart() {
        const setup = document.querySelector('#passage-start #settingsStart');
        const bar = document.querySelector('#ui-bar');
        if (!setup || !bar || document.getElementById('mac-start') ||
            typeof window.__dolOpenOverlayByKey !== 'function' ||
            !document.querySelector('#startCaption button')) return;
        const nav = document.createElement('nav');
        nav.id = 'mac-start';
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
          back.id = 'mac-back';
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
          add(label, () => window.__dolOpenOverlayByKey(key));
        }
        setup.before(nav);
      }
      window.__macGameInfo = () => {
        const bar = document.querySelector('#ui-bar');
        if (!document.getElementById('mac-start')) return window.__dolToggleSidebar?.();
        if (bar?.classList.contains('stowed')) document.querySelector('#ui-bar-toggle')?.click();
        document.documentElement.classList.toggle('mac-info');
      };
      document.addEventListener('click', event => {
        if (!event.target.closest('#ui-bar') || event.target.closest('#ui-bar-toggle, #startCaption button'))
          document.documentElement.classList.remove('mac-info');
      }, true);
      document.addEventListener('keydown', event => {
        if (event.key === 'Escape') document.documentElement.classList.remove('mac-info');
      });
      new MutationObserver(prepareStart).observe(document.documentElement, {attributes:true, attributeFilter:['class']});
      prepareStart();
    })();
    """, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
}
