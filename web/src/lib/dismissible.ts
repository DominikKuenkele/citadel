import type { Attachment } from 'svelte/attachments';

// Closes a menu on a click outside it or on Escape.
export function dismissible(close: () => void): Attachment<HTMLElement> {
	return (element) => {
		const outside = (event: Event) => {
			if (!element.contains(event.target as Node)) close();
		};
		const escape = (event: KeyboardEvent) => {
			if (event.key === 'Escape') close();
		};
		document.addEventListener('pointerdown', outside);
		document.addEventListener('contextmenu', outside);
		document.addEventListener('keydown', escape);
		return () => {
			document.removeEventListener('pointerdown', outside);
			document.removeEventListener('contextmenu', outside);
			document.removeEventListener('keydown', escape);
		};
	};
}
