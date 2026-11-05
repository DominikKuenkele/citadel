import { defineParams } from '@sveltejs/kit/params';

export const params = defineParams({
	shelf: (param) =>
		param === 'reading-list' || param === 'read' || param === 'starred' ? param : undefined
});
