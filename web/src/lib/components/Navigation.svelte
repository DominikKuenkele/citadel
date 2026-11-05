<script lang="ts">
	import { page } from '$app/state';
	import { resolve } from '$app/paths';

	// Papers and the library are what Citadel is for; the rest is set up once in a while.
	const primary = [
		{ href: resolve('/'), label: 'Papers' },
		{ href: resolve('/library'), label: 'Library' }
	];
	const secondary = [
		{ href: resolve('/topics'), label: 'Topics' },
		{ href: resolve('/settings'), label: 'Settings' },
		{ href: resolve('/status'), label: 'Status' }
	];

	function active(href: string): boolean {
		return href === resolve('/') ? page.url.pathname === href : page.url.pathname.startsWith(href);
	}
</script>

{#snippet tab(href: string, label: string, activeClass: string)}
	<a
		{href}
		aria-current={active(href) ? 'page' : undefined}
		class={[
			'rounded-md px-3 py-1.5 text-sm font-medium transition-colors',
			active(href)
				? activeClass
				: 'text-slate-700 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800'
		]}>{label}</a
	>
{/snippet}

{#each primary as { href, label } (href)}
	{@render tab(href, label, 'bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900')}
{/each}
<span class="mx-2 hidden h-5 w-px bg-slate-300 md:block dark:bg-slate-700" aria-hidden="true"
></span>
{#each secondary as { href, label } (href)}
	{@render tab(href, label, 'bg-slate-700 text-white dark:bg-slate-300 dark:text-slate-900')}
{/each}
