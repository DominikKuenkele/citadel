<script lang="ts">
	import Popover from '#lib/components/Popover.svelte';
	import { dismissible } from '#lib/ui/dismissible.ts';
	import { publishedLabel } from '#lib/format.ts';

	let {
		value,
		placeholder,
		label,
		min,
		max,
		skip,
		open = $bindable(false),
		onchange
	}: {
		value: string | undefined;
		placeholder: string;
		label: string;
		// As YYYY-MM-DD, like the value, so they compare as text.
		min?: string | undefined;
		max?: string | undefined;
		// For leaving it empty, when it was opened without being asked for.
		skip?: string;
		open?: boolean;
		onchange: (value: string | undefined) => void;
	} = $props();

	const monthNames = [
		'January',
		'February',
		'March',
		'April',
		'May',
		'June',
		'July',
		'August',
		'September',
		'October',
		'November',
		'December'
	];
	const weekdays = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];

	const iso = (y: number, m: number, d: number) =>
		`${String(y).padStart(4, '0')}-${String(m + 1).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
	const now = new Date();
	const today = iso(now.getFullYear(), now.getMonth(), now.getDate());

	let year = $state(now.getFullYear());
	let month = $state(now.getMonth());

	const blanks = $derived((new Date(year, month, 1).getDay() + 6) % 7);
	const days = $derived(new Date(year, month + 1, 0).getDate());

	// Where a range goes on is nearer than today.
	$effect.pre(() => {
		if (!open) return;
		const [y, m] = (value ?? min ?? today).split('-').map(Number);
		year = y ?? now.getFullYear();
		month = (m ?? 1) - 1;
	});

	function shift(months: number) {
		const moved = new Date(year, month + months, 1);
		year = moved.getFullYear();
		month = moved.getMonth();
	}

	function choose(day: string | undefined) {
		open = false;
		onchange(day);
	}

	const arrow =
		'flex h-7 w-7 items-center justify-center rounded-md text-lg max-md:h-11 max-md:w-11 text-slate-500 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-slate-800';
</script>

<div {@attach dismissible(() => (open = false))}>
	<button
		type="button"
		aria-label={label}
		aria-expanded={open}
		onclick={() => (open = !open)}
		class={[
			'text-xs tabular-nums focus:outline-none',
			value ? 'text-slate-900 dark:text-slate-100' : 'text-slate-400'
		]}>{value ? publishedLabel(value, 'day') : placeholder}</button
	>
	{#if open}
		<Popover
			title={label}
			place="md:top-full md:left-0 md:mt-2.5 md:w-64 md:p-2.5"
			onclose={() => (open = false)}
		>
			<div role="dialog" aria-label={label}>
				<div class="mb-2 flex items-center gap-1">
					<button type="button" class={arrow} aria-label="Previous month" onclick={() => shift(-1)}
						>‹</button
					>
					<span class="flex-1 text-center text-xs font-medium text-slate-900 dark:text-slate-100"
						>{monthNames[month]}</span
					>
					<input
						type="number"
						aria-label="Year"
						bind:value={year}
						onkeydown={(e) => e.key === 'Enter' && e.preventDefault()}
						class="w-16 rounded-md border-0 bg-slate-100 px-1.5 py-1 text-center text-xs text-slate-900 focus:outline-none [appearance:textfield] dark:bg-slate-800 dark:text-slate-100 [&::-webkit-inner-spin-button]:appearance-none"
					/>
					<button type="button" class={arrow} aria-label="Next month" onclick={() => shift(1)}
						>›</button
					>
				</div>
				<div class="grid grid-cols-7 gap-0.5 text-center text-xs">
					{#each weekdays as weekday (weekday)}
						<span class="py-1 text-slate-400">{weekday}</span>
					{/each}
					{#each { length: blanks }}<span></span>{/each}
					{#each { length: days }, index}
						{@const day = iso(year, month, index + 1)}
						<button
							type="button"
							aria-label={publishedLabel(day, 'day')}
							aria-pressed={day === value}
							disabled={(min !== undefined && day < min) || (max !== undefined && day > max)}
							onclick={() => choose(day)}
							class={[
								'rounded-md py-1 tabular-nums max-md:py-2.5 max-md:text-sm disabled:text-slate-300 disabled:hover:bg-transparent dark:disabled:text-slate-600',
								day === value
									? 'bg-blue-600 font-medium text-white'
									: 'hover:bg-slate-100 dark:hover:bg-slate-800',
								day !== value &&
									(day === today
										? 'font-semibold text-blue-600 dark:text-blue-400'
										: 'text-slate-700 dark:text-slate-300')
							]}>{index + 1}</button
						>
					{/each}
				</div>
				{#if !value && skip}
					<div class="mt-2 text-right">
						<button
							type="button"
							onclick={() => (open = false)}
							class="text-xs text-blue-600 hover:underline max-md:px-2 max-md:py-2 max-md:text-sm dark:text-blue-400"
							>{skip}</button
						>
					</div>
				{/if}
				{#if value}
					<div class="mt-2 text-right">
						<button
							type="button"
							onclick={() => choose(undefined)}
							class="text-xs text-blue-600 hover:underline max-md:px-2 max-md:py-2 max-md:text-sm dark:text-blue-400"
							>Clear</button
						>
					</div>
				{/if}
			</div>
		</Popover>
	{/if}
</div>
