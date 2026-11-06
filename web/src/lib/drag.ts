// What a dragged paper card carries, so groups can tell it from a dragged group.
export const paperDrag = 'application/x-citadel-paper';
export const groupDrag = 'application/x-citadel-group';

// A dragged card's own image would cover the groups it is dragged to, so a small label follows
// the pointer instead, beside it. The browser takes its picture right away.
export function dragLabel(event: DragEvent, text: string): void {
	const label = document.createElement('div');
	label.textContent = text;
	label.className =
		'fixed -top-24 left-0 max-w-64 truncate rounded-md bg-blue-600 px-2.5 py-1 text-xs font-medium text-white shadow-lg';
	document.body.append(label);
	event.dataTransfer?.setDragImage(label, -14, -14);
	setTimeout(() => label.remove());
}
