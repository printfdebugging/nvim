// Moves through a published help page the way Neovim moves through a help buffer: a block cursor,
// counts, motions, search, the command line, and links followed with Enter or CTRL-].
//
// A link to another page of the site swaps in that page's buffer and status line and leaves the
// rest of the window as it is, so the background image stays put. start() sets up the page shown,
// and the listeners it adds go away with the signal when the next page takes its place.
(() => {
  let page = null;
  let loading = 0;

  // An image opens over the page a third wider than the text column, or as wide as the window
  // lets it be, and shows the image file at its full resolution. It grows out of its place on the
  // page and goes back there when it closes.
  let viewer = null;
  const viewerMotion = 250;

  // The part of an image element the picture covers: the element keeps the picture's shape inside
  // its cells with object-fit contain, so the picture is centred in it.
  function pictureRect(image) {
    const box = image.getBoundingClientRect();
    const ratio = image.naturalWidth / image.naturalHeight;
    const width = Math.min(box.width, box.height * ratio);
    const height = width / ratio;
    return { left: box.left + (box.width - width) / 2, top: box.top + (box.height - height) / 2, width, height };
  }

  // Where the picture stands in the viewer, centred above its caption.
  function viewerRect(image, captionHeight) {
    const margin = Math.min(window.innerWidth, window.innerHeight) * 0.04;
    const column = document.getElementById("view").getBoundingClientRect().width;
    const ratio = image.naturalWidth / image.naturalHeight;
    let width = Math.min((column * 4) / 3, window.innerWidth - 2 * margin);
    let height = width / ratio;
    const room = window.innerHeight - 2 * margin - captionHeight;
    if (height > room) {
      height = room;
      width = height * ratio;
    }
    const left = (window.innerWidth - width) / 2;
    const top = (window.innerHeight - height - captionHeight) / 2;
    return { left, top, width, height };
  }

  // The transform that draws the picture, placed at rect "to", over rect "from".
  const lift = (from, to) => `translate(${from.left - to.left}px, ${from.top - to.top}px) scale(${from.width / to.width})`;

  const motion = () => (window.matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : viewerMotion);

  function placeViewer() {
    const rect = viewerRect(viewer.image, viewer.caption.offsetHeight);
    Object.assign(viewer.picture.style, {
      left: `${rect.left}px`,
      top: `${rect.top}px`,
      width: `${rect.width}px`,
      height: `${rect.height}px`,
    });
    Object.assign(viewer.caption.style, { left: "0", right: "0", top: `${rect.top + rect.height}px` });
    return rect;
  }

  // An image the browser is still loading opens once it is loaded. The page may draw the image
  // from a small copy: the viewer shows that copy at once and then the image file, data-full, when
  // it has arrived and is decoded.
  function openImage(image) {
    if (viewer) {
      return;
    }
    if (!image.naturalWidth) {
      if (!image.complete) {
        image.addEventListener("load", () => openImage(image), { once: true });
      }
      return;
    }
    const element = document.createElement("div");
    element.id = "viewer";
    const backdrop = document.createElement("div");
    backdrop.className = "backdrop";
    const picture = document.createElement("img");
    picture.src = image.currentSrc || image.src;
    picture.alt = image.alt;
    const caption = document.createElement("div");
    caption.className = "caption";
    caption.textContent = `${image.dataset.caption || image.alt}  ${image.dataset.size || `${image.naturalWidth}x${image.naturalHeight}`}`;
    element.append(backdrop, picture, caption);
    document.body.appendChild(element);
    viewer = { element, backdrop, picture, caption, image };

    const rect = placeViewer();
    const duration = motion();
    const easing = "cubic-bezier(0.2, 0, 0, 1)";
    picture.animate([{ transform: lift(pictureRect(image), rect) }, { transform: "none" }], { duration, easing });
    backdrop.animate([{ opacity: 0 }, { opacity: 1 }], { duration, easing });
    caption.animate([{ opacity: 0 }, { opacity: 1 }], { duration, easing });
    image.style.visibility = "hidden";

    if (image.dataset.full) {
      const full = new Image();
      full.src = image.dataset.full;
      full.decode().then(() => {
        if (viewer && viewer.picture === picture) {
          picture.src = full.src;
        }
      }, () => {});
    }

    element.addEventListener("click", () => closeImage(true));
    element.addEventListener("wheel", (event) => event.preventDefault(), { passive: false });
  }

  // Closing with animate sends the picture back to its place on the page. Without it the viewer
  // goes at once, as when another page takes the place of this one.
  function closeImage(animate) {
    if (!viewer || viewer.closing) {
      return;
    }
    const { element, backdrop, picture, caption, image } = viewer;
    viewer.closing = true;
    const finish = () => {
      element.remove();
      image.style.visibility = "";
      viewer = null;
    };
    const duration = animate && image.isConnected ? motion() : 0;
    if (duration === 0) {
      finish();
      return;
    }
    const to = picture.getBoundingClientRect();
    const easing = "cubic-bezier(0.3, 0, 0.8, 0.15)";
    const options = { duration: duration * 0.8, easing, fill: "forwards" };
    backdrop.animate([{ opacity: 1 }, { opacity: 0 }], options);
    caption.animate([{ opacity: 1 }, { opacity: 0 }], options);
    picture.animate([{ transform: "none" }, { transform: lift(pictureRect(image), to) }], options).finished.then(finish, finish);
  }

  // While the viewer is open the keys are its own: Escape, q, Enter and the space bar close it,
  // and the page under it does not move. Keys with a modifier go on to the browser, for zoom.
  window.addEventListener("keydown", (event) => {
    if (!viewer) {
      return;
    }
    event.stopImmediatePropagation();
    if (event.ctrlKey || event.metaKey || event.altKey) {
      return;
    }
    event.preventDefault();
    if (["Escape", "q", "Enter", " "].includes(event.key)) {
      closeImage(true);
    }
  }, true);

  window.addEventListener("resize", () => {
    if (viewer && !viewer.closing) {
      placeViewer();
    }
  });

  function start(signal) {
    const buffer = document.getElementById("buffer");
    const root = buffer.dataset.root;
    const name = buffer.dataset.name;
    const lines = Array.from(buffer.querySelectorAll(":scope > .l"));
    const text = lines.map((line) => line.textContent);
    const cmdline = document.getElementById("cmdline");
    const messageText = document.getElementById("message");
    const countText = document.getElementById("count");
    const bars = document.getElementById("bars");
    document.getElementById("file").textContent = "[Help][RO]";

    const cursor = document.createElement("div");
    cursor.id = "cursor";
    buffer.appendChild(cursor);

    // Images are laid out on the terminal's cells, --cell-ratio as high as they are wide, so the line
    // height follows the width of a character in the font the browser picked. The width is measured
    // over many characters, as the browser rounds that of a single one, such as the cursor.
    let cellWidth = 1;
    function fitCells() {
      const probe = document.createElement("span");
      probe.textContent = "0".repeat(100);
      probe.style.visibility = "hidden";
      lines[0].appendChild(probe);
      const width = probe.getBoundingClientRect().width / 100;
      probe.remove();
      cellWidth = width || 1;
      const ratio = Number(getComputedStyle(document.documentElement).getPropertyValue("--cell-ratio")) || 21 / 9;
      document.documentElement.style.setProperty("--lh", `${width * ratio}px`);
      bars.style.width = `${buffer.parentElement.getBoundingClientRect().width}px`;
    }

    fitCells();

    let row = 0;
    let col = 0;
    let want = 0;
    let count = "";
    let pending = "";
    let mode = "normal";
    let typed = "";
    let search = null;
    let matches = [];

    // The column each link and tag starts on, read from the text before it on its line.
    const links = [];
    const anchors = new Map();
    lines.forEach((line, r) => {
      const walker = document.createTreeWalker(line, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT);
      let c = 0;
      for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        if (node.nodeType === Node.TEXT_NODE) {
          c += node.length;
        } else if (node.tagName === "A") {
          links.push({ row: r, col: c, end: c + node.textContent.length, element: node });
        } else if (node.classList.contains("tag")) {
          anchors.set(node.id, { row: r, col: c });
        }
      }
    });

    const lineHeight = () => (lines[0] ? lines[0].getBoundingClientRect().height : 20);
    const bufferTop = () => buffer.getBoundingClientRect().top + window.scrollY;
    const windowRows = () => Math.max(1, Math.floor((window.innerHeight - bars.offsetHeight) / lineHeight()));
    const topRow = () => Math.max(0, Math.round((window.scrollY - bufferTop()) / lineHeight()));
    const lastRow = () => lines.length - 1;
    const lineEnd = (r) => Math.max(0, text[r].length - 1);
    const clamp = (value, low, high) => Math.min(Math.max(value, low), high);

    // The first row scrolls to the top of the page, so the space above the buffer shows again.
    function scrollToRow(r) {
      const top = r <= 0 ? 0 : bufferTop() + clamp(r, 0, lastRow()) * lineHeight();
      window.scrollTo(window.scrollX, top);
    }

    // The message line shows a message on the left and, for the file's own message, its line count
    // on the right. A long message is cut short with an ellipsis and leaves the count in place.
    function message(value, isError, lineCount = "") {
      messageText.textContent = value;
      countText.textContent = lineCount;
      cmdline.classList.toggle("error", Boolean(isError));
    }

    function drawCursor() {
      cursor.style.top = `calc(${row} * var(--lh))`;
      cursor.style.left = `${col}ch`;
      cursor.textContent = text[row][col] || " ";
    }

    // Moves the cursor, and scrolls only as far as it takes to keep the cursor in the window.
    function moveTo(r, c, keepWant) {
      row = clamp(r, 0, lastRow());
      col = clamp(c, 0, lineEnd(row));
      if (!keepWant) {
        want = col;
      }
      const top = topRow();
      const rows = windowRows();
      if (row < top) {
        scrollToRow(row);
      } else if (row >= top + rows) {
        scrollToRow(row - rows + 1);
      }
      scrollToColumn(col);
      drawCursor();
    }

    // The column scrolls sideways only as far as it takes to keep the cursor's cell in view. A part
    // of a pixel past the edge is rounding, and does not scroll.
    function scrollToColumn(c) {
      const view = buffer.parentElement;
      const style = getComputedStyle(view);
      const width = cellWidth;
      const shown = view.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
      const left = c * width;
      if (left < view.scrollLeft) {
        view.scrollLeft = left;
      } else if (left + width > view.scrollLeft + shown + 1) {
        view.scrollLeft = left + width - shown;
      }
    }

    function moveRows(delta) {
      const r = clamp(row + delta, 0, lastRow());
      moveTo(r, want === Infinity ? lineEnd(r) : want, true);
    }

    function scrollRows(delta, moveCursor) {
      const top = clamp(topRow() + delta, 0, Math.max(0, lastRow()));
      scrollToRow(top);
      if (moveCursor) {
        row = clamp(row + delta, 0, lastRow());
      }
      row = clamp(row, top, Math.min(lastRow(), top + windowRows() - 1));
      col = clamp(want === Infinity ? lineEnd(row) : want, 0, lineEnd(row));
      drawCursor();
    }

    function kind(r, c) {
      const char = text[r][c];
      if (char === undefined || /\s/.test(char)) {
        return 0;
      }
      return /\w/.test(char) ? 2 : 1;
    }

    function next(position) {
      if (position.c + 1 < text[position.r].length) {
        return { r: position.r, c: position.c + 1 };
      }
      return position.r < lastRow() ? { r: position.r + 1, c: -1 } : null;
    }

    function previous(position) {
      if (position.c > 0) {
        return { r: position.r, c: position.c - 1 };
      }
      return position.r > 0 ? { r: position.r - 1, c: text[position.r - 1].length } : null;
    }

    // The start of the next word, as w goes there. An empty line counts as a word.
    function wordForward(bigWord) {
      const same = (a, b) => (bigWord ? a !== 0 && b !== 0 : a === b);
      let position = { r: row, c: col };
      const start = kind(row, col);
      let step = next(position);
      while (step && step.c >= 0 && start !== 0 && same(kind(step.r, step.c), start)) {
        step = next(step);
      }
      while (step && (step.c < 0 || kind(step.r, step.c) === 0)) {
        if (step.c < 0 && text[step.r].length === 0) {
          return { r: step.r, c: 0 };
        }
        step = step.c < 0 ? { r: step.r, c: 0 } : next(step);
        if (step && step.c === 0 && text[step.r].length > 0 && kind(step.r, 0) !== 0) {
          break;
        }
      }
      return step && step.c >= 0 ? step : { r: lastRow(), c: lineEnd(lastRow()) };
    }

    function wordBackward(bigWord) {
      const same = (a, b) => (bigWord ? a !== 0 && b !== 0 : a === b);
      let step = previous({ r: row, c: col });
      while (step && kind(step.r, step.c) === 0) {
        if (text[step.r].length === 0 && step.r !== row) {
          return { r: step.r, c: 0 };
        }
        step = previous(step);
      }
      if (!step) {
        return { r: 0, c: 0 };
      }
      const k = kind(step.r, step.c);
      while (step.c > 0 && same(kind(step.r, step.c - 1), k)) {
        step = { r: step.r, c: step.c - 1 };
      }
      return step;
    }

    function wordEnd(bigWord) {
      const same = (a, b) => (bigWord ? a !== 0 && b !== 0 : a === b);
      let step = next({ r: row, c: col });
      while (step && (step.c < 0 || kind(step.r, step.c) === 0)) {
        step = step.c < 0 ? { r: step.r, c: 0 } : next(step);
      }
      if (!step) {
        return { r: row, c: col };
      }
      const k = kind(step.r, step.c);
      while (step.c + 1 < text[step.r].length && same(kind(step.r, step.c + 1), k)) {
        step = { r: step.r, c: step.c + 1 };
      }
      return step;
    }

    function paragraph(direction) {
      let r = row + direction;
      while (r > 0 && r < lastRow() && text[r].trim() !== "") {
        r += direction;
      }
      return clamp(r, 0, lastRow());
    }

    function linkAt(r, c) {
      return links.find((link) => link.row === r && c >= link.col && c < link.end);
    }

    function savePosition() {
      history.replaceState({ row, col, top: topRow() }, "");
    }

    function jumpToAnchor(id, push) {
      const anchor = anchors.get(id);
      if (!anchor) {
        return false;
      }
      if (push) {
        savePosition();
        history.pushState(null, "", `#${encodeURIComponent(id)}`);
      }
      scrollToRow(anchor.row);
      moveTo(anchor.row, anchor.col);
      savePosition();
      return true;
    }

    function follow(link) {
      const href = link.element.getAttribute("href");
      if (href.startsWith("#")) {
        jumpToAnchor(decodeURIComponent(href.slice(1)), true);
        return;
      }
      savePosition();
      if (link.element.target) {
        link.element.click();
      } else {
        go(link.element.href);
      }
    }

    function helpTag(tag) {
      const target = window.helpTags[tag];
      if (!target) {
        message(`E149: Sorry, no help for ${tag}`, true);
        return;
      }
      const [path, id] = target.split("#");
      const here = new URL(location.href);
      const there = new URL(root + path, location.href);
      if (here.pathname === there.pathname && id) {
        jumpToAnchor(decodeURIComponent(id), true);
        return;
      }
      savePosition();
      go(new URL(root + target, location.href).href);
    }

    function drawMatches() {
      buffer.querySelectorAll(".match").forEach((element) => element.remove());
      for (const match of matches) {
        const element = document.createElement("div");
        element.className = "match";
        element.style.top = `calc(${match.row} * var(--lh))`;
        element.style.left = `${match.col}ch`;
        element.textContent = text[match.row].slice(match.col, match.col + match.length);
        match.element = element;
        buffer.insertBefore(element, cursor);
      }
    }

    // Lower case searches ignore case, and a search with a capital letter in it does not.
    function setSearch(pattern) {
      let regex;
      const flags = pattern === pattern.toLowerCase() ? "gi" : "g";
      try {
        regex = new RegExp(pattern, flags);
      } catch {
        regex = new RegExp(pattern.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), flags);
      }
      search = { pattern, regex };
      matches = [];
      text.forEach((line, r) => {
        for (const found of line.matchAll(regex)) {
          if (found[0].length > 0) {
            matches.push({ row: r, col: found.index, length: found[0].length });
          }
        }
      });
      drawMatches();
    }

    function searchNext(direction) {
      if (!search) {
        message("E35: No previous regular expression", true);
        return;
      }
      if (matches.length === 0) {
        message(`E486: Pattern not found: ${search.pattern}`, true);
        return;
      }
      const after = (m) => m.row > row || (m.row === row && m.col > col);
      const before = (m) => m.row < row || (m.row === row && m.col < col);
      let match = direction > 0 ? matches.find(after) : [...matches].reverse().find(before);
      let wrapped = false;
      if (!match) {
        match = direction > 0 ? matches[0] : matches[matches.length - 1];
        wrapped = true;
      }
      matches.forEach((m) => m.element && m.element.classList.remove("current"));
      match.element.classList.add("current");
      moveTo(match.row, match.col);
      const index = matches.indexOf(match) + 1;
      const mark = direction > 0 ? "/" : "?";
      message(`${wrapped ? "search hit BOTTOM, continuing at TOP  " : ""}${mark}${search.pattern}  [${index}/${matches.length}]`, false);
    }

    function runCommand(command) {
      const value = command.trim();
      if (/^\d+$/.test(value)) {
        moveTo(Number(value) - 1, 0);
        return;
      }
      const help = value.match(/^h(?:e(?:l(?:p)?)?)?!?\s+(\S+)$/);
      if (help) {
        helpTag(help[1]);
        return;
      }
      if (/^(q|quit|clo|close|bd|bdelete)!?$/.test(value)) {
        history.back();
        return;
      }
      if (/^noh(l(s(e(a(r(c(h)?)?)?)?)?)?)?$/.test(value)) {
        search = null;
        matches = [];
        drawMatches();
        return;
      }
      if (value !== "") {
        message(`E492: Not an editor command: ${value}`, true);
      }
    }

    function startCommandLine(prompt) {
      mode = prompt;
      typed = "";
      message(prompt, false);
    }

    function commandLineKey(event) {
      if (event.key === "Escape") {
        mode = "normal";
        message("", false);
      } else if (event.key === "Enter") {
        const prompt = mode;
        mode = "normal";
        message("", false);
        if (prompt === ":") {
          runCommand(typed);
        } else if (typed !== "" || search) {
          setSearch(typed !== "" ? typed : search.pattern);
          searchNext(prompt === "/" ? 1 : -1);
        }
        return;
      } else if (event.key === "Backspace") {
        if (typed === "") {
          mode = "normal";
          message("", false);
          return;
        }
        typed = typed.slice(0, -1);
      } else if (event.key.length === 1 && !event.ctrlKey && !event.metaKey) {
        typed += event.key;
      } else {
        return;
      }
      if (mode !== "normal") {
        message(mode + typed, false);
      }
    }

    function wordUnderCursor() {
      const line = text[row];
      let start = col;
      let end = col;
      while (start > 0 && /\w/.test(line[start - 1])) {
        start--;
      }
      while (end < line.length && /\w/.test(line[end])) {
        end++;
      }
      return line.slice(start, end);
    }

    function normalKey(rawKey, event) {
      const key = event.ctrlKey ? `C-${rawKey.toLowerCase()}` : rawKey;
      const n = count === "" ? 1 : Number(count);
      const hasCount = count !== "";

      if (/^[1-9]$/.test(key) || (key === "0" && count !== "")) {
        count += key;
        return true;
      }

      const sequence = pending + key;
      pending = "";
      count = "";
      const half = Math.max(1, Math.floor(windowRows() / 2));

      switch (sequence) {
        case "j":
        case "ArrowDown":
        case "C-n":
        case "C-j":
          moveRows(n);
          break;
        case "k":
        case "ArrowUp":
        case "C-p":
          moveRows(-n);
          break;
        case "h":
        case "ArrowLeft":
        case "Backspace":
          moveTo(row, col - n);
          break;
        case "l":
        case "ArrowRight":
        case " ":
          moveTo(row, col + n);
          break;
        case "0":
        case "Home":
          moveTo(row, 0);
          break;
        case "^":
        case "_":
          moveTo(row, Math.max(0, text[row].search(/\S/)));
          break;
        case "$":
        case "End":
          moveTo(row, lineEnd(row));
          want = Infinity;
          break;
        case "w":
        case "W":
        case "b":
        case "B":
        case "e":
        case "E":
          for (let i = 0; i < n; i++) {
            const big = sequence === sequence.toUpperCase();
            const lower = sequence.toLowerCase();
            const p = lower === "w" ? wordForward(big) : lower === "b" ? wordBackward(big) : wordEnd(big);
            moveTo(p.r, p.c);
          }
          break;
        case "gg":
          moveTo(hasCount ? n - 1 : 0, 0);
          break;
        case "G":
          moveTo(hasCount ? n - 1 : lastRow(), 0);
          break;
        case "}":
          for (let i = 0; i < n; i++) moveTo(paragraph(1), 0);
          break;
        case "{":
          for (let i = 0; i < n; i++) moveTo(paragraph(-1), 0);
          break;
        case "H":
          moveTo(topRow() + n - 1, col, true);
          break;
        case "M":
          moveTo(topRow() + Math.floor(Math.min(windowRows(), lines.length - topRow()) / 2), col, true);
          break;
        case "L":
          moveTo(Math.min(lastRow(), topRow() + windowRows() - 1) - n + 1, col, true);
          break;
        case "C-d":
          scrollRows(half, true);
          break;
        case "C-u":
          scrollRows(-half, true);
          break;
        case "C-f":
        case "PageDown":
          scrollRows(windowRows() - 2, false);
          break;
        case "C-b":
        case "PageUp":
          scrollRows(-(windowRows() - 2), false);
          break;
        case "C-e":
          scrollRows(n, false);
          break;
        case "C-y":
          scrollRows(-n, false);
          break;
        case "zt":
        case "zEnter":
          scrollToRow(row);
          break;
        case "zz":
        case "z.":
          scrollToRow(row - Math.floor(windowRows() / 2));
          break;
        case "zb":
        case "z-":
          scrollToRow(row - windowRows() + 1);
          break;
        case "Enter":
        case "C-]":
        case "K": {
          const link = linkAt(row, col);
          if (link) {
            follow(link);
          } else if (sequence === "Enter") {
            moveTo(row + n, Math.max(0, text[clamp(row + n, 0, lastRow())].search(/\S/)));
          } else {
            helpTag(wordUnderCursor());
          }
          break;
        }
        case "Tab":
        case "S-Tab": {
          if (links.length === 0) break;
          const forward = !event.shiftKey;
          const after = (l) => l.row > row || (l.row === row && l.col > col);
          const before = (l) => l.row < row || (l.row === row && l.col < col);
          const link = forward
            ? links.find(after) || links[0]
            : [...links].reverse().find(before) || links[links.length - 1];
          moveTo(link.row, link.col);
          break;
        }
        case "C-o":
        case "C-t":
          savePosition();
          history.back();
          break;
        case "C-i":
          savePosition();
          history.forward();
          break;
        case "C-g":
          message(`"${name}" --${Math.round(((row + 1) * 100) / lines.length)}%--`, false, `${lines.length}L`);
          break;
        case "/":
        case "?":
        case ":":
          startCommandLine(sequence);
          break;
        case "n":
          searchNext(1);
          break;
        case "N":
          searchNext(-1);
          break;
        case "*":
        case "#": {
          const word = wordUnderCursor();
          if (word) {
            setSearch(`\\b${word}\\b`);
            searchNext(sequence === "*" ? 1 : -1);
          }
          break;
        }
        case "Escape":
          message("", false);
          break;
        case "g":
        case "z":
          pending = sequence;
          count = hasCount ? String(n) : "";
          break;
        default:
          return false;
      }
      return true;
    }

    const browserKeys = /^C-[^dufbeyoitgnjp\]]$/;

    document.addEventListener("keydown", (event) => {
      if (event.altKey || event.metaKey || event.isComposing) {
        return;
      }
      if (mode !== "normal") {
        event.preventDefault();
        commandLineKey(event);
        return;
      }
      if (event.key === "Shift" || event.key === "Control") {
        return;
      }
      if (event.ctrlKey && browserKeys.test(`C-${event.key.toLowerCase()}`)) {
        return;
      }
      const key = event.key === "Tab" && event.shiftKey ? "S-Tab" : event.key;
      const handled = normalKey(key, event);
      if (handled) {
        event.preventDefault();
      }
    }, { signal });

    // A click puts the cursor on the cell under the pointer, a click on a link follows it, and a
    // click on an image without a link opens it in the viewer.
    buffer.addEventListener("click", (event) => {
      const box = buffer.getBoundingClientRect();
      const r = Math.floor((event.clientY - box.top) / lineHeight());
      const c = Math.floor((event.clientX - box.left) / cellWidth);
      if (window.getSelection().toString() === "") {
        moveTo(r, c);
      }
      if (event.target.classList.contains("image")) {
        openImage(event.target);
        return;
      }
      const anchor = event.target.closest("a");
      if (!anchor) {
        return;
      }
      const href = anchor.getAttribute("href");
      if (href.startsWith("#")) {
        event.preventDefault();
        jumpToAnchor(decodeURIComponent(href.slice(1)), true);
      } else if (siteLink(anchor, event)) {
        event.preventDefault();
        savePosition();
        go(anchor.href);
      } else {
        savePosition();
      }
    }, { signal });

    // Scrolling with the wheel keeps the cursor in the window, as in Neovim.
    let scrolling = false;
    window.addEventListener("scroll", () => {
      if (scrolling) {
        return;
      }
      scrolling = true;
      requestAnimationFrame(() => {
        scrolling = false;
        const top = topRow();
        const bottom = Math.min(lastRow(), top + windowRows() - 1);
        if (row < top || row > bottom) {
          row = clamp(row, top, bottom);
          col = clamp(want === Infinity ? lineEnd(row) : want, 0, lineEnd(row));
          drawCursor();
        }
      });
    }, { signal });

    // A step back or forward to another place on this page; one to another page loads it.
    function popstate(state) {
      if (state) {
        scrollToRow(state.top);
        moveTo(state.row, state.col);
      } else if (location.hash) {
        jumpToAnchor(decodeURIComponent(location.hash.slice(1)), false);
      } else {
        scrollToRow(0);
        moveTo(0, 0);
      }
    }

    window.addEventListener("pagehide", savePosition, { signal });

    // Lines past the end of the buffer show a tilde, as when a file is shorter than its window.
    function fillWindow() {
      buffer.parentElement.querySelectorAll(".eob").forEach((element) => element.remove());
      const missing = windowRows() - lines.length;
      for (let i = 0; i < missing; i++) {
        const element = document.createElement("div");
        element.className = "eob";
        element.textContent = "~";
        buffer.parentElement.appendChild(element);
      }
    }

    window.addEventListener("resize", () => {
      fitCells();
      fillWindow();
    }, { signal });

    // The site font arrives after the first layout, with characters of another width.
    document.fonts.ready.then(() => {
      if (signal.aborted) {
        return;
      }
      fitCells();
      fillWindow();
      moveTo(row, col, true);
    });
    fillWindow();

    if (history.state) {
      scrollToRow(history.state.top);
      moveTo(history.state.row, history.state.col);
    } else if (location.hash && jumpToAnchor(decodeURIComponent(location.hash.slice(1)), false)) {
      // The tag's line is at the top of the window, as :help puts it.
    } else {
      scrollToRow(0);
      moveTo(0, 0);
    }
    if (!messageText.textContent) {
      message(`"${name}"`, false, `${lines.length}L`);
    }

    return { path: location.pathname, savePosition, popstate };
  }

  // A link to a page of this site, opened in this tab with a plain click. The feed, files and
  // other sites are left to the browser.
  function siteLink(anchor, event) {
    if (anchor.target || anchor.hasAttribute("download") || event.button !== 0) {
      return false;
    }
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) {
      return false;
    }
    const url = new URL(anchor.href);
    return url.origin === location.origin && /(\/|\.html)$/.test(url.pathname);
  }

  // The tags of the head that differ from page to page; the stylesheets stay loaded.
  const headTags = 'meta[name="description"], meta[property], meta[name^="twitter:"], link[rel="canonical"], link[rel="alternate"], link[rel="icon"]';

  // Fetches the page at url and puts its buffer and status line in place of these. With push the
  // page is a new entry in the history, and without it the history is already there, as after the
  // back button. A page that cannot be fetched, as one opened from a file, loads the usual way.
  async function show(url, push) {
    const ticket = ++loading;
    let html;
    try {
      const response = await fetch(url);
      if (!response.ok) {
        throw new Error(response.statusText);
      }
      html = await response.text();
    } catch {
      if (push) {
        location.href = url;
      } else {
        location.reload();
      }
      return;
    }
    if (ticket !== loading) {
      return;
    }
    const next = new DOMParser().parseFromString(html, "text/html");
    const nextBuffer = next.getElementById("buffer");
    if (!nextBuffer) {
      location.href = url;
      return;
    }

    // The address changes first, so the relative links and images of the new page are read from it.
    if (push) {
      history.pushState(null, "", url);
    }
    page.abort.abort();
    closeImage(false);
    document.title = next.title;
    document.documentElement.style.cssText = next.documentElement.style.cssText;
    document.head.querySelectorAll(headTags).forEach((element) => element.remove());
    next.head.querySelectorAll(headTags).forEach((element) => document.head.appendChild(document.importNode(element, true)));
    document.getElementById("buffer").replaceWith(document.importNode(nextBuffer, true));
    document.getElementById("right").replaceWith(document.importNode(next.getElementById("right"), true));
    document.getElementById("view").scrollLeft = 0;
    document.getElementById("message").textContent = "";
    document.getElementById("count").textContent = "";
    document.getElementById("cmdline").classList.remove("error");
    run();
  }

  function go(url) {
    const target = new URL(url, location.href);
    const here = new URL(location.href);
    if (target.pathname === here.pathname && target.search === here.search) {
      if (target.hash !== here.hash) {
        location.hash = target.hash;
      }
      return;
    }
    page.savePosition();
    show(target.href, true);
  }

  function run() {
    const abort = new AbortController();
    page = { abort, ...start(abort.signal) };
  }

  // The links of the status line, the home link among them, are outside the buffer.
  document.getElementById("bars").addEventListener("click", (event) => {
    const anchor = event.target.closest("a");
    if (anchor && siteLink(anchor, event)) {
      event.preventDefault();
      go(anchor.href);
    }
  });

  window.addEventListener("popstate", (event) => {
    if (location.pathname === page.path) {
      page.popstate(event.state);
    } else {
      show(location.href, false);
    }
  });

  history.scrollRestoration = "manual";
  run();
})();
