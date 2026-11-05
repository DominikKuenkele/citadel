<script lang="ts">
	import type { Snippet } from 'svelte';
	import type { PaperItem } from '#lib/api/generated/model/index.ts';
	import { authorsLabel, publishedLabel, tierColour, tierLabel } from '#lib/format.ts';
	import { paperDrag } from '#lib/drag.ts';

	type Detail = 'summary' | 'full' | 'compact';

	let {
		paper,
		detail,
		controls,
		below,
		children
	}: {
		paper: PaperItem;
		detail: Detail;
		controls?: Snippet;
		below?: Snippet;
		children?: Snippet;
	} = $props();

	let expanded = $state(false);
</script>

{#snippet title()}
	{#if paper.link}
		<a
			href={paper.link}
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

<article
	draggable={detail === 'compact'}
	ondragstart={(e) => {
		e.dataTransfer?.setData(paperDrag, String(paper.paperId));
		if (e.dataTransfer) e.dataTransfer.effectAllowed = 'copy';
	}}
	class={[
		'rounded-lg border border-slate-200 bg-white dark:border-slate-800 dark:bg-slate-900',
		detail === 'compact' ? 'mb-2 p-2.5 sm:px-3' : 'mb-3 p-3 sm:p-4'
	]}
>
	{#if detail === 'compact'}
		<div class="flex items-start justify-between gap-2">
			<h3 class="min-w-0 pt-1 text-sm font-semibold">{@render title()}</h3>
			{@render controls?.()}
		</div>
		<div
			class="mt-0.5 flex flex-wrap items-center gap-x-2.5 gap-y-1 text-xs text-slate-500 dark:text-slate-400"
		>
			{@render tier()}
			{#if paper.venue}<span class="max-w-[24rem] truncate">{paper.venue}</span>{/if}
			{@render meta()}
		</div>
		{@render below?.()}
	{:else}
		<div class="mb-1.5 flex flex-wrap items-center justify-between gap-2">
			<div class="min-w-0">
				{@render tier()}
				{#if paper.venue}<span class="text-xs text-slate-500 dark:text-slate-400"
						>{paper.venue}</span
					>{/if}
			</div>
			{@render controls?.()}
		</div>
		<h3 class="mb-1 text-[15px] font-semibold">{@render title()}</h3>
		<div
			class="mb-2 flex flex-wrap items-center gap-x-2.5 gap-y-1 text-xs text-slate-500 dark:text-slate-400"
		>
			{@render meta()}
		</div>
		{#if paper.comment}
			<p class="mb-2 text-xs text-slate-500 italic dark:text-slate-400">{paper.comment}</p>
		{/if}
		{#if detail === 'full'}
			<p class="text-sm text-slate-700 dark:text-slate-300">{paper.abstract}</p>
			{#if paper.sourcePdf}
				<p class="mt-2">
					<a
						href={paper.sourcePdf}
						target="_blank"
						rel="noopener noreferrer"
						class="text-xs font-medium text-blue-600 hover:text-blue-700 dark:text-blue-400"
						>PDF at the source</a
					>
				</p>
			{/if}
		{:else}
			<p class={['text-sm text-slate-700 dark:text-slate-300', !expanded && 'line-clamp-3']}>
				{paper.abstract}
			</p>
			<button
				type="button"
				onclick={() => (expanded = !expanded)}
				class="mt-1 text-xs font-medium text-blue-600 hover:text-blue-700 dark:text-blue-400"
				>{expanded ? 'Show less' : 'Show more'}</button
			>
		{/if}
		{@render below?.()}
		{@render children?.()}
	{/if}
</article>
