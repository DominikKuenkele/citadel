<script module lang="ts">
	const button =
		'rounded-md border border-slate-300 bg-white px-3.5 py-1.5 text-sm font-medium text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800';
</script>

<script lang="ts">
	let { page, pages, href }: { page: number; pages: number; href: (page: number) => string } =
		$props();
</script>

{#snippet link(enabled: boolean, target: number, label: string)}
	{#if enabled}
		<a href={href(target)} class={button}>{label}</a>
	{:else}
		<span class="{button} cursor-default opacity-60">{label}</span>
	{/if}
{/snippet}

{#if pages > 1}
	<div class="mt-6 flex flex-wrap items-center justify-center gap-2">
		{@render link(page > 1, 1, 'First')}
		{@render link(page > 1, page - 1, 'Prev')}
		<span class="px-3.5 py-1.5 text-sm text-slate-500 dark:text-slate-400">{page} / {pages}</span>
		{@render link(page < pages, page + 1, 'Next')}
	</div>
{/if}
