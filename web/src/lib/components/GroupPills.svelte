<script lang="ts">
	import {
		deleteApiPapersPaperIdGroupsGroupId,
		putApiPapersPaperIdGroupsGroupId
	} from '#lib/api/generated/client.ts';
	import type { GroupItem, LibraryEntry } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import { dismissible } from '#lib/dismissible.ts';
	import { afterChange } from '#lib/entries.ts';

	let {
		paperId,
		groups,
		entry = $bindable()
	}: { paperId: number; groups: GroupItem[]; entry: LibraryEntry | undefined } = $props();

	let open = $state(false);
	const member = $derived(new Set(entry?.groups ?? []));

	async function join(groupId: number) {
		open = false;
		entry = afterChange(ok(await putApiPapersPaperIdGroupsGroupId(paperId, groupId)), entry);
	}

	async function leave(groupId: number) {
		entry = afterChange(ok(await deleteApiPapersPaperIdGroupsGroupId(paperId, groupId)), entry);
	}
</script>

{#if groups.length > 0}
	<div class="mt-1.5 flex flex-wrap items-center gap-1 text-xs">
		{#each groups.filter((g) => member.has(g.groupId)) as g (g.groupId)}
			<span
				class="inline-flex items-center rounded-full bg-slate-100 py-0.5 pl-2 text-slate-700 dark:bg-slate-800 dark:text-slate-200"
			>
				{g.path.join(' / ')}
				<button
					type="button"
					onclick={() => leave(g.groupId)}
					title="Take out of {g.name}"
					aria-label="Take out of {g.name}"
					class="ml-0.5 rounded-full px-1.5 text-slate-400 hover:text-red-600">×</button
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
				class="rounded-full border border-dashed border-slate-300 px-2 py-0.5 text-slate-500 hover:border-slate-400 hover:text-slate-700 dark:border-slate-700 dark:text-slate-400 dark:hover:text-slate-200"
				>+</button
			>
			{#if open}
				<div
					class="absolute left-0 z-10 mt-1 max-h-72 w-64 overflow-y-auto rounded-lg border border-slate-200 bg-white p-1 shadow-lg dark:border-slate-800 dark:bg-slate-900"
				>
					{#each groups.filter((g) => !member.has(g.groupId)) as g (g.groupId)}
						<button
							type="button"
							onclick={() => join(g.groupId)}
							style:padding-left="{0.5 + g.depth * 0.9}rem"
							class="block w-full rounded py-1 pr-2 text-left text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-800"
							>{g.name}</button
						>
					{/each}
				</div>
			{/if}
		</div>
	</div>
{/if}
