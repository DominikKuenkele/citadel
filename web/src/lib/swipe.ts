import type { Attachment } from 'svelte/attachments';

// Android keeps the screen's edges for its back gesture.
const edge = 28;
const slide = 'transform 170ms ease-out';

// Horizontal swipes anywhere on the screen, unless they start on something that uses one itself.
// The element follows the finger with `preview` beside it, which stands in for the next page.
export function swipeable(
	canGo: (direction: 1 | -1) => boolean,
	preview: (direction: 1 | -1) => HTMLElement,
	go: (direction: 1 | -1) => Promise<void>
): Attachment<HTMLElement> {
	return (element) => {
		let start: { x: number; y: number; time: number } | undefined;
		let dragging = false;
		let dx = 0;
		let settling = false;
		let shown: { direction: 1 | -1; panel: HTMLElement } | undefined;

		const show = (direction: 1 | -1) => {
			if (shown?.direction === direction) return;
			shown?.panel.remove();
			shown = undefined;
			if (!canGo(direction)) return;
			const panel = preview(direction);
			panel.setAttribute('aria-hidden', 'true');
			// Fixed, so that it widens nothing and stays put when the next page scrolls to its top.
			const top = Math.max(0, element.getBoundingClientRect().top);
			panel.style.cssText = `position: fixed; z-index: 10; top: ${top}px; bottom: 0; left: ${direction * innerWidth + element.offsetLeft}px; width: ${element.offsetWidth}px; overflow: hidden; pointer-events: none; padding: ${getComputedStyle(element).padding}`;
			document.body.append(panel);
			shown = { direction, panel };
		};

		const move = (offset: number, transition = 'none') => {
			for (const moved of [element, shown?.panel]) {
				if (!moved) continue;
				moved.style.transition = transition;
				moved.style.transform = offset ? `translateX(${offset}px)` : '';
			}
		};
		const after = (milliseconds: number) => new Promise((done) => setTimeout(done, milliseconds));
		const reset = () => {
			element.style.transition = '';
			element.style.transform = '';
			shown?.panel.remove();
			shown = undefined;
			settling = false;
		};
		const springBack = async () => {
			settling = true;
			move(0, slide);
			await after(170);
			reset();
		};

		const down = (event: TouchEvent) => {
			const touch = event.touches[0];
			const target = event.target as Element;
			dragging = false;
			start =
				!settling &&
				event.touches.length === 1 &&
				touch &&
				touch.clientX > edge &&
				touch.clientX < innerWidth - edge &&
				!target.closest('input, textarea, select, [data-no-swipe]')
					? { x: touch.clientX, y: touch.clientY, time: event.timeStamp }
					: undefined;
		};

		const moved = (event: TouchEvent) => {
			const touch = event.touches[0];
			if (!start || !touch || getSelection()?.toString()) return;
			dx = touch.clientX - start.x;
			const dy = touch.clientY - start.y;
			if (!dragging) {
				if (Math.abs(dx) < 10 && Math.abs(dy) < 10) return;
				if (Math.abs(dy) > Math.abs(dx)) {
					start = undefined;
					return;
				}
				dragging = true;
			}
			const direction = dx < 0 ? 1 : -1;
			show(direction);
			// With nowhere to go, it gives a little and no more.
			move(canGo(direction) ? dx : dx / 4);
		};

		const up = async (event: TouchEvent) => {
			if (!start || !dragging) return (start = undefined);
			const direction = dx < 0 ? 1 : -1;
			const flicked = Math.abs(dx) > 40 && event.timeStamp - start.time < 250;
			start = undefined;
			dragging = false;
			if (!canGo(direction) || !(flicked || Math.abs(dx) > innerWidth / 4)) return springBack();
			settling = true;
			const arrived = go(direction);
			move(-direction * innerWidth, slide);
			// The preview stands in until the page is there, however long it takes.
			await Promise.all([arrived, after(170)]);
			reset();
		};

		const cancel = () => {
			if (dragging) springBack();
			start = undefined;
			dragging = false;
		};

		document.addEventListener('touchstart', down, { passive: true });
		document.addEventListener('touchmove', moved, { passive: true });
		document.addEventListener('touchend', up, { passive: true });
		document.addEventListener('touchcancel', cancel, { passive: true });
		return () => {
			document.removeEventListener('touchstart', down);
			document.removeEventListener('touchmove', moved);
			document.removeEventListener('touchend', up);
			document.removeEventListener('touchcancel', cancel);
		};
	};
}
