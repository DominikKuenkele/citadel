<script lang="ts" generics="Value extends string">
	import Popover from '#lib/components/Popover.svelte';
	import { dismissible } from '#lib/ui/dismissible.ts';

	let {
		value,
		options,
		label,
		onchange,
		placeholder = '',
		boxed = false,
		align = 'right'
	}: {
		value: Value;
		options: [Value, string][];
		label: string;
		onchange: (value: Value) => void;
		// Shown while the value is none of the options.
		placeholder?: string;
		// On its own, not inside a filter bar's box.
		boxed?: boolean;
		align?: 'left' | 'right';
	} = $props();

	let open = $state(false);
	let active = $state(0);
	const shown = $derived(options.find(([key]) => key === value)?.[1] ?? placeholder);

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
		class={[
			'inline-flex items-center gap-1 text-xs font-medium text-slate-900 focus:outline-none dark:text-slate-100',
			boxed &&
				'rounded-md border border-slate-300 bg-white px-2 py-1 max-md:px-3 max-md:py-2.5 max-md:text-sm dark:border-slate-700 dark:bg-slate-950'
		]}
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
		<Popover
			title={label}
			place="{align === 'right' ? 'md:right-0' : 'md:left-0'} {boxed
				? 'md:mt-1'
				: 'md:mt-2.5'} md:min-w-44 md:p-1"
			onclose={() => (open = false)}
		>
			<ul id="{label}-options" role="listbox" aria-label={label}>
				{#each options as [key, text], index (key)}
					<li role="option" aria-selected={key === value}>
						<button
							type="button"
							tabindex="-1"
							onclick={() => choose(key)}
							onpointerenter={() => (active = index)}
							class={[
								'flex w-full items-center justify-between gap-3 rounded-md px-2.5 py-1.5 text-left text-xs max-md:py-3 max-md:text-sm',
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
		</Popover>
	{/if}
</div>
