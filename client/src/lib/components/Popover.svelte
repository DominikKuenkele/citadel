<script lang="ts">
	import type { Snippet } from 'svelte';
	import { draggableDown } from '#lib/ui/sheetDrag.ts';

	let {
		title,
		onclose,
		place,
		children
	}: {
		title: string;
		onclose: () => void;
		// `md:` classes, for where it sits beside its button; narrow screens get a bottom sheet.
		place: string;
		children: Snippet;
	} = $props();
</script>

<button
	type="button"
	tabindex="-1"
	aria-label="Close"
	onclick={onclose}
	data-no-swipe
	class="fixed inset-0 z-40 touch-none bg-black/50 md:hidden"
></button>
<div
	{@attach draggableDown(onclose)}
	data-no-swipe
	data-popover
	class="sheet z-50 rounded-lg border border-slate-200 bg-white dark:bg-slate-900 shadow-lg max-md:fixed max-md:inset-x-0 max-md:bottom-0 max-md:flex max-md:max-h-[75dvh] max-md:flex-col max-md:overflow-hidden max-md:rounded-t-2xl max-md:rounded-b-none max-md:border-x-0 max-md:border-b-0 md:absolute dark:border-slate-700 {place}"
>
	<div data-sheet-handle class="shrink-0 touch-none px-4 pt-2 pb-2 md:hidden">
		<div class="mx-auto mb-3 h-1 w-10 rounded-full bg-slate-300 dark:bg-slate-700"></div>
		<h2 class="text-sm font-semibold text-slate-900 dark:text-slate-100">{title}</h2>
	</div>
	<!-- Scrolls on its own, so that nothing passes the handle. -->
	<div
		data-sheet-content
		class="max-md:min-h-0 max-md:flex-1 max-md:overflow-y-auto max-md:overscroll-contain max-md:px-4 max-md:pb-5"
	>
		{@render children()}
	</div>
</div>
