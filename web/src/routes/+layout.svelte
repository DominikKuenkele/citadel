<script lang="ts">
	import '../app.css';
	import { afterNavigate } from '$app/navigation';
	import { asset, resolve } from '$app/paths';
	import { getApiMe } from '#lib/api/generated/client.ts';
	import { isApp, signedIn } from '#lib/app.ts';
	import Navigation from '#lib/components/Navigation.svelte';
	import { toggleTheme } from '#lib/theme.ts';
	import type { LayoutProps } from './$types';

	let { children }: LayoutProps = $props();

	const me = isApp && !signedIn() ? undefined : getApiMe().then((response) => response.data);
	let menuOpen = $state(false);
	afterNavigate(() => (menuOpen = false));
</script>

<header
	class="border-b border-slate-200 bg-white px-3 py-2 sm:px-6 sm:py-3 dark:border-slate-800 dark:bg-slate-900"
>
	<div class="mx-auto flex max-w-6xl items-center gap-x-2 px-6">
		<a href={resolve('/')}>
			<img src={asset('logo.png')} alt="Citadel" class="h-20 w-auto shrink-0 rounded-lg" />
		</a>
		<nav class="hidden md:flex md:flex-1 md:items-center md:justify-center md:gap-1">
			<Navigation />
		</nav>
		<span
			class="ml-auto hidden truncate text-sm text-slate-500 md:ml-0 md:block dark:text-slate-400"
		>
			{#await me then user}{user?.name}{/await}
		</span>
		<button
			type="button"
			onclick={toggleTheme}
			aria-label="Switch between light and dark"
			class="ml-auto flex h-9 w-9 items-center justify-center rounded-md border border-slate-300 bg-white text-slate-700 md:ml-0 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200"
		>
			<svg viewBox="0 0 20 20" class="h-5 w-5" fill="none" stroke="currentColor" stroke-width="1.8"
				><path d="M16.5 11.5A7 7 0 1 1 8.5 3.5a5.5 5.5 0 0 0 8 8z" /></svg
			>
		</button>
		<div class="relative md:hidden">
			<button
				type="button"
				onclick={() => (menuOpen = !menuOpen)}
				aria-label="Navigation"
				aria-expanded={menuOpen}
				class="flex h-9 w-9 items-center justify-center rounded-md border border-slate-300 bg-white text-slate-700 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200"
			>
				<svg viewBox="0 0 20 20" class="h-5 w-5" fill="none" stroke="currentColor" stroke-width="2"
					><path d="M3 5h14M3 10h14M3 15h14" /></svg
				>
			</button>
			{#if menuOpen}
				<nav
					class="absolute right-0 z-10 mt-2 flex w-48 flex-col gap-1 rounded-lg border border-slate-200 bg-white p-2 shadow-lg dark:border-slate-800 dark:bg-slate-900"
				>
					<Navigation />
				</nav>
			{/if}
		</div>
	</div>
</header>

<main class="mx-auto max-w-6xl px-3 py-4 sm:px-6 sm:py-6">
	{@render children()}
</main>
