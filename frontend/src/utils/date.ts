import type { Timestamp } from '@bufbuild/protobuf/wkt'

export function tsToDate(ts: Timestamp): Date {
    return new Date(Number(ts.seconds) * 1000 + Math.floor(ts.nanos / 1e6))
}

export function fmtDate(ts: Timestamp | undefined): string {
    if (!ts) return '-'
    return tsToDate(ts).toLocaleString()
}
