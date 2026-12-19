// Reordering a list by dragging its rows, for the remote admin's lists.
// A finger drags a row by its handle (touch-action: none on the handle
// only, so the rest of the row still scrolls the page), and a mouse drags
// the row by any part once it moves a few pixels, so a click stays a click.
// The dragged row follows the pointer, the rows it passes shift aside, and
// the drop calls move(from, to). Rows carry the class order-row.

function scrollParent(el) {
  for (let p = el.parentElement; p; p = p.parentElement) {
    const flow = getComputedStyle(p).overflowY;
    if ((flow === 'auto' || flow === 'scroll') && p.scrollHeight > p.clientHeight) return p;
  }
  return document.scrollingElement;
}
export function orderable(row, handle, index, move) {
  row.classList.add('order-row');
  let drag = null;
  // The dragged row follows the pointer. It takes the place of
  // every row whose middle it has passed, and the rows between
  // shift by its height.
  const place = () => {
    const dy = drag.y - drag.startY + drag.scroller.scrollTop - drag.startScroll;
    row.style.transform = `translateY(${dy}px)`;
    const center = drag.tops[index] + drag.heights[index] / 2 + dy;
    let to = index;
    drag.rows.forEach((_, i) => {
      const middle = drag.tops[i] + drag.heights[i] / 2;
      if (i < index && center < middle) to = Math.min(to, i);
      if (i > index && center > middle) to = Math.max(to, i);
    });
    drag.to = to;
    drag.rows.forEach((other, i) => {
      if (i === index) return;
      const shift = i >= to && i < index ? drag.heights[index]
        : i > index && i <= to ? -drag.heights[index] : 0;
      other.style.transform = shift ? `translateY(${shift}px)` : '';
    });
  };
  // A row held near the top or bottom edge scrolls a long list.
  const edge = () => {
    if (!drag) return;
    const s = drag.scroller;
    const box = s === document.scrollingElement
      ? { top: 0, bottom: window.innerHeight } : s.getBoundingClientRect();
    const step = drag.y < box.top + 56 ? -8 : drag.y > box.bottom - 56 ? 8 : 0;
    if (step) { s.scrollTop += step; place(); }
    drag.frame = requestAnimationFrame(edge);
  };
  const begin = () => {
    drag.active = true;
    try { row.setPointerCapture(drag.id); } catch (_) {}
    row.classList.add('dragging');
    drag.rows.forEach((other) => { if (other !== row) other.classList.add('order-shift'); });
    window.getSelection()?.removeAllRanges();
    drag.frame = requestAnimationFrame(edge);
  };
  const finish = (drop) => {
    if (!drag) return;
    const d = drag;
    drag = null;
    cancelAnimationFrame(d.frame);
    row.classList.remove('dragging');
    d.rows.forEach((other) => {
      other.classList.remove('order-shift');
      other.style.transform = '';
    });
    if (row.hasPointerCapture(d.id)) row.releasePointerCapture(d.id);
    if (drop && d.active && d.to !== index) move(index, d.to);
  };
  row.addEventListener('pointerdown', (e) => {
    if (drag || e.button !== 0) return;
    const finger = e.pointerType !== 'mouse';
    // A press on a switch lands on its slider, not on its input.
    if (finger ? !handle.contains(e.target) : e.target.closest('button, input, a, .switch')) return;
    const rows = [...row.parentElement.children]
      .filter((el) => el.classList.contains('order-row'));
    const boxes = rows.map((el) => el.getBoundingClientRect());
    const scroller = scrollParent(row);
    drag = { id: e.pointerId, rows, tops: boxes.map((b) => b.top),
      heights: boxes.map((b) => b.height), startY: e.clientY, y: e.clientY,
      scroller, startScroll: scroller.scrollTop, to: index, active: false };
    // A finger on the handle means a drag. A mouse press becomes
    // one once it moves, so a plain click stays a click.
    if (finger) begin();
  });
  row.addEventListener('pointermove', (e) => {
    if (!drag || e.pointerId !== drag.id) return;
    drag.y = e.clientY;
    if (!drag.active) {
      if (Math.abs(drag.y - drag.startY) <= 6) return;
      begin();
    }
    place();
  });
  row.addEventListener('pointerup', (e) => { if (drag && e.pointerId === drag.id) finish(true); });
  row.addEventListener('pointercancel', (e) => { if (drag && e.pointerId === drag.id) finish(false); });
  row.addEventListener('selectstart', (e) => { if (drag) e.preventDefault(); });
}
