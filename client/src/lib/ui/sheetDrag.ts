import type { Attachment } from 'svelte/attachments';

const slide = 'transform 160ms ease-out';

// On narrow screens a sheet follows the finger down, always from its handle and from its content
// once that is scrolled to its start, and closes once it has gone far enough or was flicked.
export function draggableDown(onclose: () => void): Attachment<HTMLElement> {
	return (sheet) => {
		let start: { y: number; time: number; onHandle: boolean } | undefined;
		let dy = 0;
		const content = sheet.querySelector('[data-sheet-content]');

		const down = (event: TouchEvent) => {
			const touch = event.touches[0];
			const target = event.target as Element;
			const inField = target.closest('input, textarea, select, [data-drag-handle]');
			dy = 0;
			start =
				touch && !inField && innerWidth < 768 && event.touches.length === 1
					? {
							y: touch.clientY,
							time: event.timeStamp,
							onHandle: target.closest('[data-sheet-handle]') !== null
						}
					: undefined;
		};
		const moved = (event: TouchEvent) => {
			const touch = event.touches[0];
			if (!start || !touch) return;
			dy = touch.clientY - start.y;
			if (dy <= 0 || ((content?.scrollTop ?? 0) > 0 && !start.onHandle)) {
				start = dy > 0 ? undefined : start;
				dy = 0;
				sheet.style.transform = '';
				return;
			}
			event.preventDefault();
			sheet.style.transition = 'none';
			sheet.style.transform = `translateY(${dy}px)`;
		};
		const up = (event: TouchEvent) => {
			if (!start || dy === 0) return;
			const flicked = dy > 30 && event.timeStamp - start.time < 250;
			start = undefined;
			sheet.style.transition = slide;
			if (flicked || dy > sheet.offsetHeight / 3) {
				sheet.style.transform = 'translateY(100%)';
				setTimeout(onclose, 160);
			} else {
				sheet.style.transform = '';
			}
		};

		sheet.addEventListener('touchstart', down, { passive: true });
		sheet.addEventListener('touchmove', moved, { passive: false });
		sheet.addEventListener('touchend', up, { passive: true });
		return () => {
			sheet.removeEventListener('touchstart', down);
			sheet.removeEventListener('touchmove', moved);
			sheet.removeEventListener('touchend', up);
		};
	};
}
