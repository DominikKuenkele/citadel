<script lang="ts">
	import type { Snippet } from 'svelte';
	import type { PaperItem } from '#lib/api/generated/model/index.ts';
	import { authorsLabel, publishedLabel, tierColour, tierLabel } from '#lib/format.ts';
	import { dragLabel, paperDrag } from '#lib/drag.ts';

	let {
		paper,
		startOpen,
		grabbable = false,
		controls,
		below,
		children
	}: {
		paper: PaperItem;
		startOpen: boolean;
		// Can be dragged, onto a group of the tree beside the list.
		grabbable?: boolean;
		controls?: Snippet;
		below?: Snippet;
		children?: Snippet;
	} = $props();

	let open = $derived(startOpen);
	let expanded = $state(false);
	let longAbstract = $state(false);
	let inText = $state(false);

	function startDrag(event: DragEvent) {
		event.dataTransfer?.setData(paperDrag, String(paper.paperId));
		dragLabel(event, paper.title);
	}

	// Text is for selecting and typing, so a press there must not start a drag. On mousedown,
	// as WebKit sends no pointerdown for the first press after a drag.
	function pressed(event: MouseEvent) {
		inText = (event.target as Element).closest('textarea, input, [data-text]') !== null;
	}

	function clicked(event: MouseEvent) {
		const element = event.target as Element;
		if (element.closest('a, button, input, textarea, select, details, [data-actions]')) return;
		if (getSelection()?.toString()) return;
		open = !open;
	}
</script>

{#snippet title()}
	{#if paper.link}
		<a
			href={paper.link}
			draggable={!grabbable}
			target="_blank"
			rel="noopener noreferrer"
			class="text-blue-600 hover:underline dark:text-blue-400">{paper.title}</a
		>
	{:else}
		{paper.title}
	{/if}
{/snippet}

{#snippet meta()}
	<span>{authorsLabel(paper.authors)}</span>
	<span>{publishedLabel(paper.publishedOn, paper.datePrecision)}</span>
	{#if paper.citationCount !== undefined}<span>{paper.citationCount} citations</span>{/if}
{/snippet}

{#snippet tier()}
	<span class="mr-2 rounded px-2 py-0.5 text-xs font-semibold text-white {tierColour[paper.tier]}"
		>{tierLabel[paper.tier]}</span
	>
{/snippet}

<!-- The chevron is the keyboard's way to do what a click on the tile does. -->
<!-- svelte-ignore a11y_no_noninteractive_element_interactions, a11y_click_events_have_key_events -->
<article
	draggable={grabbable && !inText}
	ondragstart={startDrag}
	onmousedown={pressed}
	onclick={clicked}
	class="mb-2 cursor-pointer rounded-lg border border-slate-200 bg-white p-2.5 sm:px-3 dark:border-slate-800 dark:bg-slate-900"
>
	<div class="flex items-start justify-between gap-2">
		<h3 class="min-w-0 pt-1 text-sm font-semibold">{@render title()}</h3>
		<div class="flex shrink-0 items-center gap-1" data-actions>
			{@render controls?.()}
			<button
				type="button"
				aria-expanded={open}
				aria-label={open ? 'Hide details' : 'Show details'}
				title={open ? 'Hide details' : 'Show details'}
				onclick={() => (open = !open)}
				class="flex h-8 w-6 items-center justify-center rounded text-slate-400 hover:bg-slate-100 hover:text-slate-600 dark:hover:bg-slate-800 dark:hover:text-slate-200"
			>
				<svg
					viewBox="0 0 20 20"
					class={['h-4 w-4 transition-transform', open && 'rotate-180']}
					fill="none"
					stroke="currentColor"
					stroke-width="2"
					aria-hidden="true"><path d="m5 8 5 5 5-5" /></svg
				>
			</button>
		</div>
	</div>
	<div
		class="mt-0.5 flex flex-wrap items-center gap-x-2.5 gap-y-1 text-xs text-slate-500 dark:text-slate-400"
	>
		{@render tier()}
		{#if paper.venue}<span class="max-w-[24rem] truncate">{paper.venue}</span>{/if}
		{@render meta()}
	</div>
	<div data-actions>{@render below?.()}</div>
	{#if open}
		<div class="mt-2.5">
			{#if paper.comment}
				<p data-text class="mb-2 cursor-text text-xs text-slate-500 italic dark:text-slate-400">
					{paper.comment}
				</p>
			{/if}
			<p
				data-text
				{@attach (element) => {
					longAbstract = element.scrollHeight > element.clientHeight;
				}}
				class={[
					'cursor-text text-sm text-slate-700 dark:text-slate-300',
					!expanded && 'line-clamp-3'
				]}
			>
				{paper.abstract}
			</p>
			{#if longAbstract || expanded}
				<button
					type="button"
					onclick={() => (expanded = !expanded)}
					class="mt-1 text-xs font-medium text-blue-600 hover:text-blue-700 dark:text-blue-400"
					>{expanded ? 'Show less' : 'Show more'}</button
				>
			{/if}
			{#if paper.sourcePdf}
				<a
					href={paper.sourcePdf}
					target="_blank"
					rel="noopener noreferrer"
					draggable={!grabbable}
					class="mt-2 block w-fit text-xs font-medium text-blue-600 hover:text-blue-700 dark:text-blue-400"
					>PDF at the source</a
				>
			{/if}
			<div data-actions>{@render children?.()}</div>
		</div>
	{/if}
</article>
