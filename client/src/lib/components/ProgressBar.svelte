<script lang="ts">
	import { countLabel } from '#lib/format.ts';

	let {
		title,
		total,
		segments
	}: { title: string; total: number; segments: [number, string, string][] } = $props();

	// Segments without papers are left out of both the bar and the legend.
	const shown = $derived(segments.filter(([n]) => n > 0));
	const share = (n: number) => (total > 0 ? (n * 100) / total : 0);
</script>

<div>
	<div class="mb-1 text-sm font-medium">{title}</div>
	<div class="flex h-2.5 overflow-hidden rounded bg-slate-200 dark:bg-slate-800">
		{#each shown as [n, label, colour] (label)}
			<div class="h-full {colour}" style:width="{share(n)}%" title="{label}: {countLabel(n)}"></div>
		{/each}
	</div>
	<ul class="mt-1.5 flex flex-wrap gap-x-4 gap-y-1 text-xs text-slate-500 dark:text-slate-400">
		{#each shown as [n, label, colour] (label)}
			<li class="flex items-center gap-1.5">
				<span class="inline-block h-2 w-2 rounded-full {colour}"></span>
				{countLabel(n)}
				{label} ({Math.floor(share(n))}%)
			</li>
		{/each}
	</ul>
</div>
