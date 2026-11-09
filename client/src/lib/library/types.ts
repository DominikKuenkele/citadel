import type {
	EntryOutcome,
	GroupItem,
	GroupsOutcome,
	PaperPage,
	ReadStatus,
	VenueSuggestion
} from '#lib/api/generated/model/index.ts';
import type { Filters } from '#lib/papers.ts';

export type Sort = NonNullable<Filters['sort']>;
export type Matching = NonNullable<Filters['match']>;

// What the pages do with the library, wherever it is kept.
export interface Library {
	// What the list can be ordered by.
	sorts: Sort[];
	// How a search can find papers.
	matchings: Matching[];
	libraryPage(filters: Filters, page?: number): Promise<PaperPage>;
	groups(): Promise<GroupItem[]>;
	venues(query: string): Promise<VenueSuggestion[]>;
	setStar(paperId: number, starred: boolean): Promise<EntryOutcome>;
	setStatus(paperId: number, status: ReadStatus | undefined): Promise<EntryOutcome>;
	joinGroup(paperId: number, groupId: number): Promise<EntryOutcome>;
	leaveGroup(paperId: number, groupId: number): Promise<EntryOutcome>;
	createGroup(name: string, parent: number | undefined): Promise<GroupsOutcome>;
	renameGroup(groupId: number, name: string): Promise<GroupsOutcome>;
	moveGroup(groupId: number, parent: number | undefined, position: number): Promise<GroupsOutcome>;
	deleteGroup(groupId: number): Promise<GroupsOutcome>;
	importPdf(paperId: number): Promise<EntryOutcome>;
	linkPdf(paperId: number, file: File): Promise<EntryOutcome>;
	removePdf(paperId: number): Promise<EntryOutcome>;
	openPdf(paperId: number): void;
	// Brings it up to date with the server, for what changes there behind its back.
	refresh(): Promise<void>;
	// Before anything else: a library kept for someone else must not reach this account.
	signedInAs(user: string): Promise<void>;
}
