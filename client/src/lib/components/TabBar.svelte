<script lang="ts">
	import { recalled } from '#lib/filterMemory.svelte.ts';
	import { shownPath } from '#lib/pending.ts';
	import { isActive, tabs } from '#lib/tabs.ts';
</script>

<nav
	aria-label="Pages"
	class="fixed inset-x-0 bottom-0 z-30 flex border-t border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 md:hidden"
>
	{#each tabs as { href, label, icon } (href)}
		{@const active = isActive(href, shownPath())}
		<a
			href={href + recalled(href)}
			aria-current={active ? 'page' : undefined}
			class={[
				'flex flex-1 flex-col items-center gap-0.5 py-2 text-[11px] font-medium',
				active ? 'text-blue-600 dark:text-blue-400' : 'text-slate-500 dark:text-slate-400'
			]}
		>
			<svg
				viewBox="0 0 20 20"
				class="h-5 w-5"
				fill="none"
				stroke="currentColor"
				stroke-width="1.7"
				stroke-linecap="round"
				stroke-linejoin="round"
				aria-hidden="true"><path d={icon} /></svg
			>
			{label}
		</a>
	{/each}
</nav>
