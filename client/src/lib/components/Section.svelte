<script lang="ts">
	import type { Snippet } from 'svelte';

	let { label, hint, children }: { label?: string; hint?: string; children: Snippet } = $props();
</script>

<section
	class="rounded-lg border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 p-3 sm:p-4"
>
	{#if label}
		<h2 class="mb-1 text-xs font-bold tracking-wider text-slate-500 dark:text-slate-400 uppercase">
			{label}
		</h2>
	{/if}
	{#if hint}<p class="mb-3 text-xs text-slate-500 dark:text-slate-400">{hint}</p>{/if}
	{@render children()}
</section>
