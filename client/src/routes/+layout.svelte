<script lang="ts">
	import '../app.css';
	import { afterNavigate, beforeNavigate, goto, preloadData } from '$app/navigation';
	import { asset, resolve } from '$app/paths';
	import { navigating, page } from '$app/state';
	import { getApiMe } from '#lib/api/generated/client.ts';
	import { isApp, signedIn } from '#lib/app.ts';
	import Navigation from '#lib/components/Navigation.svelte';
	import Toast from '#lib/components/Toast.svelte';
	import TabBar from '#lib/components/TabBar.svelte';
	import { recalled, remember } from '#lib/filterMemory.svelte.ts';
	import { swipeable } from '#lib/ui/swipe.ts';
	import { isActive, tabs } from '#lib/tabs.ts';
	import { toggleTheme } from '#lib/theme.ts';
	import type { LayoutProps } from './$types';

	let { children }: LayoutProps = $props();

	const me =
		isApp && !signedIn()
			? undefined
			: getApiMe()
					.then((response) => response.data)
					.catch(() => undefined);
	afterNavigate(({ to }) => {
		if (to) remember(to.url.pathname, to.url.search);
	});

	const showsTabs = $derived(!page.url.pathname.startsWith(resolve('/connect')));
	// Going to another page shows it at once, loading; within a page the list stays until the
	// next one is there.
	const leaving = $derived(navigating.to !== null && navigating.to.route.id !== page.route.id);

	// A touch keyboard stays up until told otherwise, also after Enter did what it does.
	function closeKeyboard(event: KeyboardEvent) {
		const field = event.target as HTMLElement;
		if (
			event.key === 'Enter' &&
			field.tagName === 'INPUT' &&
			matchMedia('(pointer: coarse)').matches
		)
			setTimeout(() => field.blur());
	}

	const neighbour = (direction: 1 | -1) => {
		const current = tabs.findIndex(({ href }) => isActive(href, page.url.pathname));
		return current < 0 ? undefined : tabs[current + direction];
	};

	// What each tab last looked like, to show beside the page while swiping towards it.
	let content: HTMLElement | undefined = $state();
	const snapshots = new Map<string, HTMLElement>();

	beforeNavigate(({ from }) => {
		const tab = from && tabs.find(({ href }) => isActive(href, from.url.pathname));
		if (!tab || !content || innerWidth >= 768) return;
		const snapshot = document.createElement('div');
		snapshot.append(...Array.from(content.children, (child) => child.cloneNode(true)));
		snapshots.set(tab.href, snapshot);
	});

	function preview(direction: 1 | -1): HTMLElement {
		const next = neighbour(direction);
		// A head start: the page is usually there by the time the swipe ends.
		if (next) preloadData(next.href + recalled(next.href));
		const known = next && snapshots.get(next.href);
		if (known) return known.cloneNode(true) as HTMLElement;
		const placeholder = document.createElement('div');
		placeholder.className = 'space-y-3';
		placeholder.innerHTML = '<div class="h-24 rounded-lg bg-track"></div>'.repeat(4);
		return placeholder;
	}

	async function swipe(direction: 1 | -1) {
		const next = neighbour(direction);
		if (next) await goto(next.href + recalled(next.href));
	}
</script>

<svelte:document onkeydown={closeKeyboard} />

<header class="border-b border-line bg-surface px-3 py-2 sm:px-6 sm:py-3">
	<div class="mx-auto flex max-w-6xl items-center gap-x-2 px-6">
		<a href={resolve('/')}>
			<!-- At its shown sizes, as WebKit scales images down coarsely. -->
			<img
				src={asset('logo-160.png')}
				srcset="{asset('logo-48.png')} 48w, {asset('logo-80.png')} 80w, {asset(
					'logo-160.png'
				)} 160w, {asset('logo-240.png')} 240w"
				sizes="(min-width: 640px) 80px, 48px"
				alt="Citadel"
				class="h-12 w-auto shrink-0 rounded-lg sm:h-20"
			/>
		</a>
		<nav class="hidden md:flex md:flex-1 md:items-center md:justify-center md:gap-1">
			<Navigation />
		</nav>
		<span class="ml-auto hidden truncate text-sm text-muted md:ml-0 md:block">
			{#await me then user}{user?.name}{/await}
		</span>
		<button
			type="button"
			onclick={toggleTheme}
			aria-label="Switch between light and dark"
			class="ml-auto flex h-9 w-9 items-center justify-center rounded-md border border-control bg-surface text-strong md:ml-0"
		>
			<svg viewBox="0 0 20 20" class="h-5 w-5" fill="none" stroke="currentColor" stroke-width="1.8"
				><path d="M16.5 11.5A7 7 0 1 1 8.5 3.5a5.5 5.5 0 0 0 8 8z" /></svg
			>
		</button>
	</div>
</header>

<!-- Clipped, so that the page moving aside while swiping never widens the document. -->
<div class="overflow-x-clip">
	<main
		bind:this={content}
		{@attach swipeable((direction) => neighbour(direction) !== undefined, preview, swipe)}
		class={['mx-auto max-w-6xl px-3 py-4 sm:px-6 sm:py-6', showsTabs && 'max-md:pb-20']}
	>
		{#if isApp}
			{#await import('#lib/components/SyncNotice.svelte') then { default: SyncNotice }}
				<SyncNotice />
			{/await}
		{/if}
		{#if leaving}
			<div role="status" aria-label="Loading" class="loading flex justify-center py-24">
				<svg
					viewBox="0 0 24 24"
					class="h-7 w-7 text-link motion-safe:animate-spin"
					fill="none"
					aria-hidden="true"
				>
					<circle
						cx="12"
						cy="12"
						r="9.5"
						stroke="currentColor"
						stroke-width="2.5"
						class="opacity-20"
					/>
					<path
						d="M21.5 12A9.5 9.5 0 0 0 12 2.5"
						stroke="currentColor"
						stroke-width="2.5"
						stroke-linecap="round"
					/>
				</svg>
			</div>
		{:else}
			{@render children()}
		{/if}
	</main>
</div>

{#if showsTabs}<TabBar />{/if}

<Toast />

{#if navigating.to && !leaving}<div
		class="progress fixed inset-x-0 top-0 z-50 h-0.5 bg-blue-500"
	></div>{/if}
