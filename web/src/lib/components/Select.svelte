<script lang="ts" generics="Value extends string">
	import { dismissible } from '#lib/dismissible.ts';

	let {
		value,
		options,
		label,
		onchange
	}: {
		value: Value;
		options: [Value, string][];
		label: string;
		onchange: (value: Value) => void;
	} = $props();

	let open = $state(false);
	let active = $state(0);
	const shown = $derived(options.find(([key]) => key === value)?.[1] ?? '');

	function toggle() {
		active = Math.max(
			0,
			options.findIndex(([key]) => key === value)
		);
		open = !open;
	}

	function choose(key: Value) {
		open = false;
		if (key !== value) onchange(key);
	}

	function keydown(event: KeyboardEvent) {
		if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
			event.preventDefault();
			if (!open) return toggle();
			const step = event.key === 'ArrowDown' ? 1 : options.length - 1;
			active = (active + step) % options.length;
		} else if ((event.key === 'Enter' || event.key === ' ') && open) {
			event.preventDefault();
			const option = options[active];
			if (option) choose(option[0]);
		}
	}
</script>

<div class="relative" {@attach dismissible(() => (open = false))}>
	<button
		type="button"
		role="combobox"
		aria-label={label}
		aria-expanded={open}
		aria-haspopup="listbox"
		aria-controls="{label}-options"
		onclick={toggle}
		onkeydown={keydown}
		class="inline-flex items-center gap-1 text-xs font-medium text-slate-900 focus:outline-none dark:text-slate-100"
	>
		{shown}
		<svg
			viewBox="0 0 20 20"
			class={['h-3 w-3 text-slate-400 transition-transform', open && 'rotate-180']}
			fill="none"
			stroke="currentColor"
			stroke-width="2.5"
			aria-hidden="true"><path d="m5 8 5 5 5-5" /></svg
		>
	</button>
	{#if open}
		<ul
			id="{label}-options"
			role="listbox"
			aria-label={label}
			class="absolute left-0 z-20 mt-2.5 min-w-44 sm:right-0 sm:left-auto rounded-lg border border-slate-200 bg-white p-1 shadow-lg dark:border-slate-700 dark:bg-slate-900"
		>
			{#each options as [key, text], index (key)}
				<li role="option" aria-selected={key === value}>
					<button
						type="button"
						tabindex="-1"
						onclick={() => choose(key)}
						onpointerenter={() => (active = index)}
						class={[
							'flex w-full items-center justify-between gap-3 rounded-md px-2.5 py-1.5 text-left text-xs',
							index === active && 'bg-slate-100 dark:bg-slate-800',
							key === value
								? 'font-medium text-blue-600 dark:text-blue-400'
								: 'text-slate-700 dark:text-slate-300'
						]}
					>
						{text}
						{#if key === value}<span aria-hidden="true">✓</span>{/if}
					</button>
				</li>
			{/each}
		</ul>
	{/if}
</div>
