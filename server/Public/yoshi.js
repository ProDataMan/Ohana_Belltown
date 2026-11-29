// Yoshi, Ohana's cartoon mascot: a caricature of founder Kyle "Yosh"
// Yoshimura (drawn from photos of him): purple OHANA cap, clear-framed
// glasses, gray stubble beard, big grin, pink hibiscus aloha shirt and a
// flower lei, throwing a shaka. Drawn as inline SVG (nothing to download) so
// he appears instantly; his moves (pop up, head shake, shaka wave, cheer,
// shrug) are CSS in style.css, picked by the class passed in.
//
// Used by the menu-scan popups (menu-section.js), the review prompt and the
// "we're closed" note (nav.js, which loads this file on demand), the 404
// page, the staff print kit and the deal-post maker. /images/yoshi.svg is a
// standalone copy for places that need a file (email, link previews).
(function () {
  if (window.ohanaYoshi) return;
  const SVG = `
  <svg class="yoshi__CLASS__" viewBox="0 0 200 220" __A11Y__>
    <g class="yoshi-body">
      <path d="M40 220 C40 160 70 140 100 140 C130 140 160 160 160 220 Z" fill="#e8467c"/>
      <ellipse cx="58" cy="196" rx="9" ry="3.5" fill="#2f9e74" transform="rotate(-30 58 196)"/><ellipse cx="66" cy="179.9" rx="4.6" ry="6.6" fill="#ffd166" transform="rotate(0 66 186)"/><ellipse cx="66" cy="179.9" rx="4.6" ry="6.6" fill="#ffd166" transform="rotate(72 66 186)"/><ellipse cx="66" cy="179.9" rx="4.6" ry="6.6" fill="#ffd166" transform="rotate(144 66 186)"/><ellipse cx="66" cy="179.9" rx="4.6" ry="6.6" fill="#ffd166" transform="rotate(216 66 186)"/><ellipse cx="66" cy="179.9" rx="4.6" ry="6.6" fill="#ffd166" transform="rotate(288 66 186)"/><circle cx="66" cy="186" r="2.4" fill="#ffd166"/><ellipse cx="140" cy="206" rx="9" ry="3.5" fill="#2f9e74" transform="rotate(25 140 206)"/><ellipse cx="132" cy="191.4" rx="5.0" ry="7.2" fill="#fff3c4" transform="rotate(0 132 198)"/><ellipse cx="132" cy="191.4" rx="5.0" ry="7.2" fill="#fff3c4" transform="rotate(72 132 198)"/><ellipse cx="132" cy="191.4" rx="5.0" ry="7.2" fill="#fff3c4" transform="rotate(144 132 198)"/><ellipse cx="132" cy="191.4" rx="5.0" ry="7.2" fill="#fff3c4" transform="rotate(216 132 198)"/><ellipse cx="132" cy="191.4" rx="5.0" ry="7.2" fill="#fff3c4" transform="rotate(288 132 198)"/><circle cx="132" cy="198" r="2.6" fill="#ffd166"/><ellipse cx="96" cy="207.6" rx="3.4" ry="4.8" fill="#ffd166" transform="rotate(0 96 212)"/><ellipse cx="96" cy="207.6" rx="3.4" ry="4.8" fill="#ffd166" transform="rotate(72 96 212)"/><ellipse cx="96" cy="207.6" rx="3.4" ry="4.8" fill="#ffd166" transform="rotate(144 96 212)"/><ellipse cx="96" cy="207.6" rx="3.4" ry="4.8" fill="#ffd166" transform="rotate(216 96 212)"/><ellipse cx="96" cy="207.6" rx="3.4" ry="4.8" fill="#ffd166" transform="rotate(288 96 212)"/><circle cx="96" cy="212" r="1.8" fill="#ffd166"/><ellipse cx="118" cy="182" rx="9" ry="3.5" fill="#2f9e74" transform="rotate(-10 118 182)"/><ellipse cx="52" cy="210.2" rx="2.9" ry="4.2" fill="#fff3c4" transform="rotate(0 52 214)"/><ellipse cx="52" cy="210.2" rx="2.9" ry="4.2" fill="#fff3c4" transform="rotate(72 52 214)"/><ellipse cx="52" cy="210.2" rx="2.9" ry="4.2" fill="#fff3c4" transform="rotate(144 52 214)"/><ellipse cx="52" cy="210.2" rx="2.9" ry="4.2" fill="#fff3c4" transform="rotate(216 52 214)"/><ellipse cx="52" cy="210.2" rx="2.9" ry="4.2" fill="#fff3c4" transform="rotate(288 52 214)"/><circle cx="52" cy="214" r="1.5" fill="#ffd166"/><ellipse cx="148" cy="172.2" rx="2.9" ry="4.2" fill="#ffd166" transform="rotate(0 148 176)"/><ellipse cx="148" cy="172.2" rx="2.9" ry="4.2" fill="#ffd166" transform="rotate(72 148 176)"/><ellipse cx="148" cy="172.2" rx="2.9" ry="4.2" fill="#ffd166" transform="rotate(144 148 176)"/><ellipse cx="148" cy="172.2" rx="2.9" ry="4.2" fill="#ffd166" transform="rotate(216 148 176)"/><ellipse cx="148" cy="172.2" rx="2.9" ry="4.2" fill="#ffd166" transform="rotate(288 148 176)"/><circle cx="148" cy="176" r="1.5" fill="#ffd166"/>
      <path d="M100 160 V220" stroke="#c2185b" stroke-width="2"/>
      <circle cx="104" cy="186" r="2.2" fill="#fff"/><circle cx="104" cy="204" r="2.2" fill="#fff"/>
      <path d="M85 140 L100 165 L115 140 Z" fill="#f6f6f4"/>
      <path d="M84 140 L100 162 L88 170 L78 146 Z M116 140 L100 162 L112 170 L122 146 Z" fill="#c2185b"/>
      <g class="yoshi-lei"><g><ellipse cx="68" cy="144.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 68 148)"/><ellipse cx="68" cy="144.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 68 148)"/><ellipse cx="68" cy="144.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 68 148)"/><ellipse cx="68" cy="144.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 68 148)"/><ellipse cx="68" cy="144.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 68 148)"/><circle cx="68" cy="148" r="1.5" fill="#ffd166"/></g><g><ellipse cx="76" cy="153.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 76 157)"/><ellipse cx="76" cy="153.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 76 157)"/><ellipse cx="76" cy="153.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 76 157)"/><ellipse cx="76" cy="153.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 76 157)"/><ellipse cx="76" cy="153.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 76 157)"/><circle cx="76" cy="157" r="1.5" fill="#ffd166"/></g><g><ellipse cx="86" cy="160.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 86 164)"/><ellipse cx="86" cy="160.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 86 164)"/><ellipse cx="86" cy="160.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 86 164)"/><ellipse cx="86" cy="160.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 86 164)"/><ellipse cx="86" cy="160.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 86 164)"/><circle cx="86" cy="164" r="1.5" fill="#ffd166"/></g><g><ellipse cx="97" cy="164.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 97 168)"/><ellipse cx="97" cy="164.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 97 168)"/><ellipse cx="97" cy="164.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 97 168)"/><ellipse cx="97" cy="164.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 97 168)"/><ellipse cx="97" cy="164.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 97 168)"/><circle cx="97" cy="168" r="1.5" fill="#ffd166"/></g><g><ellipse cx="108" cy="163.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 108 167)"/><ellipse cx="108" cy="163.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 108 167)"/><ellipse cx="108" cy="163.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 108 167)"/><ellipse cx="108" cy="163.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 108 167)"/><ellipse cx="108" cy="163.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 108 167)"/><circle cx="108" cy="167" r="1.5" fill="#ffd166"/></g><g><ellipse cx="118" cy="158.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 118 162)"/><ellipse cx="118" cy="158.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 118 162)"/><ellipse cx="118" cy="158.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 118 162)"/><ellipse cx="118" cy="158.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 118 162)"/><ellipse cx="118" cy="158.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 118 162)"/><circle cx="118" cy="162" r="1.5" fill="#ffd166"/></g><g><ellipse cx="127" cy="151.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 127 155)"/><ellipse cx="127" cy="151.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 127 155)"/><ellipse cx="127" cy="151.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 127 155)"/><ellipse cx="127" cy="151.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 127 155)"/><ellipse cx="127" cy="151.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 127 155)"/><circle cx="127" cy="155" r="1.5" fill="#ffd166"/></g><g><ellipse cx="134" cy="143.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 134 147)"/><ellipse cx="134" cy="143.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 134 147)"/><ellipse cx="134" cy="143.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 134 147)"/><ellipse cx="134" cy="143.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 134 147)"/><ellipse cx="134" cy="143.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 134 147)"/><circle cx="134" cy="147" r="1.5" fill="#ffd166"/></g></g>
    </g>
    <g class="yoshi-arm">
      <path d="M150 168 C168 150 172 130 168 112" stroke="#e8467c" stroke-width="18" stroke-linecap="round" fill="none"/>
      <path d="M160 152 l6 -4 M166 136 l6 -2" stroke="#ffd166" stroke-width="4" stroke-linecap="round"/>
      <g class="yoshi-shaka">
        <ellipse cx="168" cy="100" rx="13" ry="12" fill="#dba67c"/>
        <rect x="174" y="72" width="9" height="26" rx="4.5" fill="#dba67c" transform="rotate(28 178 92)"/>
        <rect x="138" y="94" width="24" height="10" rx="5" fill="#dba67c" transform="rotate(-28 160 100)"/>
        <path d="M160 96 H174 M160 102 H174" stroke="#b9845b" stroke-width="2" stroke-linecap="round"/>
      </g>
    </g>
    <g class="yoshi-head">
      <ellipse cx="100" cy="92" rx="54" ry="52" fill="#dba67c"/>
      <ellipse cx="46" cy="96" rx="7" ry="10" fill="#c99168"/>
      <ellipse cx="154" cy="96" rx="7" ry="10" fill="#c99168"/>
      <path d="M48 100 C50 132 72 146 100 146 C128 146 150 132 152 100 C146 118 132 126 122 122 C110 130 90 130 78 122 C68 126 54 118 48 100 Z" fill="#a39e97" fill-opacity="0.55"/>
      <ellipse cx="68" cy="110" rx="7" ry="4" fill="#e88a7a" fill-opacity="0.45"/>
      <ellipse cx="132" cy="110" rx="7" ry="4" fill="#e88a7a" fill-opacity="0.45"/>
      <path d="M97 98 Q100 108 104 106" stroke="#b9845b" stroke-width="3" stroke-linecap="round" fill="none"/>
      <path d="M78 114 Q100 104 122 114 Q112 111 100 112 Q88 111 78 114 Z" fill="#8f8c87"/>
      <path class="yoshi-mouth" d="M76 116 Q100 146 124 116 Q100 122 76 116 Z" fill="#7a2e22"/>
      <path d="M79 117 Q100 122 121 117 L119 124 Q100 128 81 124 Z" fill="#ffffff"/>
      <ellipse cx="100" cy="133" rx="8" ry="3.5" fill="#e0707a"/>
      <path d="M70 78 Q80 73 90 77 M110 77 Q120 73 130 78" stroke="#6b6660" stroke-width="3.5" stroke-linecap="round" fill="none"/>
      <path d="M74 92 Q81 85 88 92 M112 92 Q119 85 126 92" stroke="#2b1d16" stroke-width="3.5" stroke-linecap="round" fill="none"/>
      <rect x="64" y="80" width="32" height="24" rx="7" fill="#ffffff" fill-opacity="0.28" stroke="#c4c8cc" stroke-width="3.5"/>
      <rect x="104" y="80" width="32" height="24" rx="7" fill="#ffffff" fill-opacity="0.28" stroke="#c4c8cc" stroke-width="3.5"/>
      <path d="M69 85 L75 85 M109 85 L115 85" stroke="#fff" stroke-width="2.5" stroke-linecap="round"/>
      <path d="M96 88 Q100 85 104 88 M64 86 L48 84 M136 86 L152 84" stroke="#c4c8cc" stroke-width="3.5" stroke-linecap="round" fill="none"/>
      <g class="yoshi-hat">
        <path d="M46 72 C46 18 154 18 154 72 Z" fill="#7a3fc6"/>
        <path d="M62 50 C68 38 80 32 92 30" stroke="#9a66dc" stroke-width="5" stroke-linecap="round" fill="none"/>
        <path d="M100 26 V72 M70 32 Q80 50 76 72 M130 32 Q120 50 124 72" stroke="#6431a8" stroke-width="2" fill="none"/>
        <circle cx="100" cy="24" r="4.5" fill="#6431a8"/>
        <text x="100" y="63" text-anchor="middle" font-family="'Nunito Sans', 'Arial Rounded MT Bold', Arial, sans-serif" font-size="20" font-weight="800" fill="#fff" letter-spacing="1">OHANA</text>
        <path d="M40 72 Q100 62 160 72 Q162 82 100 82 Q38 82 40 72 Z" fill="#6431a8"/>
        <path d="M46 74 Q100 66 154 74" stroke="#53288d" stroke-width="2" fill="none"/>
      </g>
    </g>
  </svg>
`;

  /// Yosh's own recordings, if they've been added to the site. Until then
  /// the speaker button reads the line in the phone's built-in voice.
  const availability = {};
  const players = {};

  window.ohanaYoshi = {
    /// The drawing. extraClass: 'yoshi-cheer' (nods and waves), 'yoshi-mini'
    /// (small, for notes and toasts), 'yoshi-shrug'; label: what a screen
    /// reader hears (empty = decorative).
    svg(extraClass = '', label = 'Yoshi, our mascot, in his purple OHANA cap, grinning and throwing a shaka') {
      const a11y = label ? `role="img" aria-label="${label.replace(/"/g, '&quot;')}"` : 'aria-hidden="true" focusable="false"';
      return SVG.replace('__CLASS__', extraClass ? ` ${extraClass}` : '').replace('__A11Y__', a11y);
    },

    /// Says a line: plays audioUrl if that file is on the site; otherwise,
    /// only when the guest tapped (phones block sound until a tap anyway),
    /// the phone's voice reads it.
    async say(line, audioUrl, tapped) {
      if (audioUrl) {
        if (!(audioUrl in availability)) {
          availability[audioUrl] = fetch(audioUrl, { method: 'HEAD' }).then((r) => r.ok).catch(() => false);
        }
        if (await availability[audioUrl]) {
          try {
            players[audioUrl] = players[audioUrl] || new Audio(audioUrl);
            players[audioUrl].currentTime = 0;
            await players[audioUrl].play();
          } catch {
            // The browser wants a tap first; the speaker button will do it.
          }
          return;
        }
      }
      if (!tapped || !('speechSynthesis' in window)) return;
      const utterance = new SpeechSynthesisUtterance(line);
      utterance.rate = 0.95;
      utterance.pitch = 0.8;
      window.speechSynthesis.cancel();
      window.speechSynthesis.speak(utterance);
    },
  };
})();
