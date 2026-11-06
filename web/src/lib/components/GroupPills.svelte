<script lang="ts">
	import {
		deleteApiPapersPaperIdGroupsGroupId,
		putApiPapersPaperIdGroupsGroupId
	} from '#lib/api/generated/client.ts';
	import type { GroupItem, LibraryEntry } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import Popover from '#lib/components/Popover.svelte';
	import { dismissible } from '#lib/dismissible.ts';
	import { afterChange, optimistically } from '#lib/entries.ts';

	let {
		paperId,
		groups,
		onchange,
		entry = $bindable()
	}: {
		paperId: number;
		groups: GroupItem[];
		onchange: (() => void) | undefined;
		entry: LibraryEntry | undefined;
	} = $props();

	let open = $state(false);
	const member = $derived(new Set(entry?.groups ?? []));

	const show = (next: LibraryEntry | undefined) => (entry = next);

	async function join(groupId: number) {
		open = false;
		const before = entry;
		const groups = [...(before?.groups ?? []), groupId];
		await optimistically(before, { groups }, show, async () => {
			return afterChange(ok(await putApiPapersPaperIdGroupsGroupId(paperId, groupId)), before);
		});
		onchange?.();
	}

	async function leave(groupId: number) {
		const before = entry;
		const groups = (before?.groups ?? []).filter((id) => id !== groupId);
		await optimistically(before, { groups }, show, async () => {
			return afterChange(ok(await deleteApiPapersPaperIdGroupsGroupId(paperId, groupId)), before);
		});
		onchange?.();
	}
</script>

{#if groups.length > 0}
	<div
		class="mt-1.5 flex flex-wrap items-center gap-1 text-xs max-md:mt-2.5 max-md:gap-2 max-md:text-sm"
	>
		{#each groups.filter((g) => member.has(g.groupId)) as g (g.groupId)}
			<span
				class="inline-flex items-center rounded-full bg-slate-100 py-0.5 pl-2 text-slate-700 max-md:pl-3 dark:bg-slate-800 dark:text-slate-200"
			>
				{g.path.join(' / ')}
				<button
					type="button"
					onclick={() => leave(g.groupId)}
					title="Take out of {g.name}"
					aria-label="Take out of {g.name}"
					class="ml-0.5 rounded-full px-1.5 text-slate-400 hover:text-red-600 max-md:px-2.5 max-md:py-1 max-md:text-base"
					>×</button
				>
			</span>
		{/each}
		<div class="relative" {@attach dismissible(() => (open = false))}>
			<button
				type="button"
				onclick={() => (open = !open)}
				title="Add to a group"
				aria-label="Add to a group"
				aria-expanded={open}
				class="rounded-full border border-dashed border-slate-300 px-2 py-0.5 text-slate-500 max-md:px-3.5 max-md:py-1.5 max-md:text-base hover:border-slate-400 hover:text-slate-700 dark:border-slate-700 dark:text-slate-400 dark:hover:text-slate-200"
				>+</button
			>
			{#if open}
				<Popover
					title="Add to a group"
					place="md:left-0 md:mt-1 md:max-h-72 md:w-64 md:overflow-y-auto md:p-1"
					onclose={() => (open = false)}
				>
					{#each groups.filter((g) => !member.has(g.groupId)) as g (g.groupId)}
						<button
							type="button"
							onclick={() => join(g.groupId)}
							style:padding-left="{0.5 + g.depth * 0.9}rem"
							class="block w-full rounded py-1 pr-2 text-left text-slate-700 max-md:py-2.5 max-md:text-sm hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-800"
							>{g.name}</button
						>
					{/each}
				</Popover>
			{/if}
		</div>
	</div>
{/if}
