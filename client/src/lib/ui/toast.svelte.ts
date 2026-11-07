const shownFor = 4000;

export const toast = $state({ message: undefined as string | undefined });

let timer: ReturnType<typeof setTimeout> | undefined;

export function showToast(message: string): void {
	toast.message = message;
	clearTimeout(timer);
	timer = setTimeout(() => (toast.message = undefined), shownFor);
}
