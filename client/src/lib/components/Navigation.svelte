<script lang="ts">
	import { afterNavigate } from '$app/navigation';
	import { recalled, remember } from '#lib/filterMemory.ts';
	import { shownPath } from '#lib/pending.svelte.ts';
	import { isActive, primaryTabs, secondaryTabs } from '#lib/tabs.ts';

	afterNavigate(({ to }) => {
		if (to) remember(to.url.pathname, to.url.search);
	});
</script>

{#snippet tab(href: string, label: string, activeClass: string)}
	<a
		href={href + recalled(href)}
		aria-current={isActive(href, shownPath()) ? 'page' : undefined}
		class={[
			'rounded-md px-3 py-1.5 text-sm font-medium transition-colors',
			isActive(href, shownPath())
				? activeClass
				: 'text-slate-700 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800'
		]}>{label}</a
	>
{/snippet}

{#each primaryTabs as { href, label } (href)}
	{@render tab(href, label, 'bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900')}
{/each}
<span class="mx-2 hidden h-5 w-px bg-slate-300 md:block dark:bg-slate-700" aria-hidden="true"
></span>
{#each secondaryTabs as { href, label } (href)}
	{@render tab(href, label, 'bg-slate-700 text-white dark:bg-slate-300 dark:text-slate-900')}
{/each}
