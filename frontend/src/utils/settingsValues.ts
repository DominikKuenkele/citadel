import { create } from '@bufbuild/protobuf'
import type { Value } from '@bufbuild/protobuf/wkt'
import { ListValueSchema, StructSchema, ValueSchema } from '@bufbuild/protobuf/wkt'
import type { SettingsMap } from '../types/ui'

export function valueToJs(v: Value): unknown {
    switch (v.kind.case) {
        case 'boolValue': return v.kind.value
        case 'numberValue': return v.kind.value
        case 'stringValue': return v.kind.value
        case 'listValue': return v.kind.value.values.map(valueToJs)
        case 'nullValue': return null
        case 'structValue':
            return Object.fromEntries(
                Object.entries(v.kind.value.fields).map(([k, val]) => [k, valueToJs(val)])
            )
        default: return undefined
    }
}

export function jsToValue(v: unknown): Value {
    if (typeof v === 'boolean') {
        return create(ValueSchema, { kind: { case: 'boolValue', value: v } })
    }
    if (typeof v === 'number') {
        return create(ValueSchema, { kind: { case: 'numberValue', value: v } })
    }
    if (typeof v === 'string') {
        return create(ValueSchema, { kind: { case: 'stringValue', value: v } })
    }
    if (Array.isArray(v)) {
        return create(ValueSchema, {
            kind: {
                case: 'listValue',
                value: create(ListValueSchema, { values: v.map(jsToValue) }),
            },
        })
    }
    if (typeof v === 'object' && v !== null) {
        return create(ValueSchema, {
            kind: {
                case: 'structValue',
                value: create(StructSchema, {
                    fields: Object.fromEntries(
                        Object.entries(v as Record<string, unknown>).map(([k, val]) => [k, jsToValue(val)])
                    ),
                }),
            },
        })
    }
    return create(ValueSchema, { kind: { case: 'nullValue', value: 0 } })
}

export function settingsFromResponse(raw: Record<string, Value>): SettingsMap {
    return Object.fromEntries(Object.entries(raw).map(([k, v]) => [k, valueToJs(v)]))
}
