<script lang="ts">
	import type { Score } from '#lib/api/generated/model/index.ts';
	import { factorColour, factorLabel, percent, rawLabel } from '#lib/format.ts';

	let { score }: { score: Score } = $props();

	const totalWeight = $derived(score.components.reduce((sum, c) => sum + c.weight, 0));
	const share = (weight: number) => (totalWeight <= 0 ? 0 : weight / totalWeight);
	const totalColour = $derived(
		score.total >= 0.6
			? 'text-emerald-600 dark:text-emerald-400'
			: score.total >= 0.35
				? 'text-amber-600 dark:text-amber-400'
				: 'text-slate-500 dark:text-slate-400'
	);
</script>

{#snippet row(label: string, value: number, colour: string, detail: string)}
	<div class="grid grid-cols-[76px_1fr_40px] items-center gap-2 sm:grid-cols-[88px_1fr_44px_150px]">
		<span class="text-slate-500 dark:text-slate-400">{label}</span>
		<div class="h-1.5 overflow-hidden rounded bg-slate-200 dark:bg-slate-800">
			<div class="h-full" style:width={percent(value)} style:background={colour}></div>
		</div>
		<span class="text-right text-slate-600 dark:text-slate-300">{percent(value)}</span>
		<span class="hidden text-slate-400 sm:block">{detail}</span>
	</div>
{/snippet}

<details class="group mt-2">
	<summary
		class="flex cursor-pointer list-none items-center gap-2 [&::-webkit-details-marker]:hidden"
	>
		<div class="flex h-2.5 flex-1 overflow-hidden rounded bg-slate-200 dark:bg-slate-800">
			{#each score.components as c (c.factor)}
				<div
					style:width={percent(share(c.weight) * c.value)}
					style:background={factorColour[c.factor]}
					title="{factorLabel[c.factor]}: {percent(c.value)}"
				></div>
			{/each}
		</div>
		<span class="min-w-9 text-right text-xs font-bold {totalColour}">{percent(score.total)}</span>
		<span class="text-[10px] text-slate-400 transition-transform group-open:rotate-180">▼</span>
	</summary>
	<div class="mt-2 space-y-1.5 text-xs">
		{#each score.components as c (c.factor)}
			{@render row(
				factorLabel[c.factor],
				c.value,
				factorColour[c.factor],
				`${rawLabel(c, score)} · weight ${c.weight.toFixed(2)}`
			)}
		{/each}
		{#if score.textMatch !== undefined}
			{@render row('Text match', score.textMatch, '#16a34a', 'sort only, not in total')}
		{/if}
	</div>
</details>
