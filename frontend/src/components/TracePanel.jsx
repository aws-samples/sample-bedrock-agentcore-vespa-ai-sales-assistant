import { useState } from 'react'

const eventColors = {
  user: 'border-indigo-300 bg-indigo-50',
  tool_start: 'border-amber-300 bg-amber-50',
  tool: 'border-blue-300 bg-blue-50',
  tool_result: 'border-emerald-300 bg-emerald-50',
  error: 'border-red-300 bg-red-50',
  result: 'border-green-300 bg-green-50',
}
const eventIcons = { user: '💬', tool_start: '⚡', tool: '🔧', tool_result: '📦', error: '❌', result: '✅' }

function TraceEntry({ entry }) {
  const [expanded, setExpanded] = useState(false)
  const color = eventColors[entry.type] || 'border-slate-200 bg-white'
  const icon = eventIcons[entry.type] || '•'

  return (
    <div className={`border-l-2 ${color} rounded-r px-2 py-1 text-[11px]`}>
      <div className="flex items-center justify-between cursor-pointer" onClick={() => setExpanded(!expanded)}>
        <div className="flex items-center gap-1.5 min-w-0">
          <span className="text-[10px]">{icon}</span>
          <span className="font-medium text-slate-700 truncate">{entry.label}</span>
        </div>
        <div className="flex items-center gap-2 flex-shrink-0">
          <span className="text-[9px] text-slate-400">{entry.time}</span>
          {entry.detail && (
            <svg className={`w-2.5 h-2.5 text-slate-400 transition-transform ${expanded ? 'rotate-90' : ''}`} fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M9 5l7 7-7 7" />
            </svg>
          )}
        </div>
      </div>
      {expanded && entry.detail && (
        <pre className="mt-1 text-[10px] text-slate-600 bg-slate-50 rounded p-2 overflow-x-auto max-h-[300px] overflow-y-auto whitespace-pre-wrap break-all">
          {typeof entry.detail === 'string' ? entry.detail : JSON.stringify(entry.detail, null, 2)}
        </pre>
      )}
    </div>
  )
}

function InteractionGroup({ interaction, defaultExpanded }) {
  const [expanded, setExpanded] = useState(defaultExpanded)
  const eventCount = interaction.events.length
  const toolCount = interaction.events.filter(e => e.type === 'tool').length
  const hasError = interaction.events.some(e => e.type === 'error')

  return (
    <div className="border border-slate-200 rounded-lg overflow-hidden">
      <button onClick={() => setExpanded(!expanded)}
        className={`w-full px-3 py-1.5 flex items-center justify-between text-left transition-colors ${
          expanded ? 'bg-slate-200' : 'bg-slate-100 hover:bg-slate-200'
        }`}>
        <div className="flex items-center gap-2 min-w-0">
          <svg className={`w-3 h-3 text-slate-500 transition-transform flex-shrink-0 ${expanded ? 'rotate-90' : ''}`} fill="none" stroke="currentColor" viewBox="0 0 24 24">
            <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M9 5l7 7-7 7" />
          </svg>
          <span className="text-[11px] font-semibold text-slate-800 truncate">{interaction.label}</span>
          {hasError && <span className="text-[9px] bg-red-100 text-red-600 rounded px-1">error</span>}
        </div>
        <div className="flex items-center gap-3 flex-shrink-0">
          {toolCount > 0 && <span className="text-[10px] text-blue-600 font-medium">{toolCount} tools</span>}
          <span className="text-[9px] bg-slate-300 text-slate-600 rounded-full px-1.5">{eventCount}</span>
          <span className="text-[10px] text-slate-500">{interaction.timestamp}</span>
        </div>
      </button>
      {expanded && (
        <div className="px-2 py-1.5 space-y-0.5 bg-white">
          {interaction.events.map((entry, i) => <TraceEntry key={i} entry={entry} />)}
        </div>
      )}
    </div>
  )
}

export default function TracePanel({ traces, onClear }) {
  const [expanded, setExpanded] = useState(false)

  const interactions = []
  let current = null
  for (const trace of traces) {
    if (trace.type === 'user') {
      if (current) interactions.push(current)
      current = { label: trace.label, timestamp: trace.time, events: [trace] }
    } else if (current) {
      current.events.push(trace)
    }
  }
  if (current) interactions.push(current)

  const reversed = [...interactions].reverse()

  return (
    <div className={`border-t border-slate-200 bg-white transition-all duration-200 flex-shrink-0 ${
      expanded ? 'h-[300px]' : 'h-8'
    }`}>
      <button onClick={() => setExpanded(!expanded)}
        className="w-full h-8 px-4 flex items-center justify-between bg-slate-800 hover:bg-slate-700 transition-colors">
        <div className="flex items-center gap-2">
          <svg className="w-3.5 h-3.5 text-slate-400" fill="none" stroke="currentColor" viewBox="0 0 24 24">
            <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M9 5H7a2 2 0 00-2 2v12a2 2 0 002 2h10a2 2 0 002-2V7a2 2 0 00-2-2h-2M9 5a2 2 0 002 2h2a2 2 0 002-2M9 5a2 2 0 012-2h2a2 2 0 012 2" />
          </svg>
          <span className="text-xs font-medium text-slate-300">Agent Trace</span>
          {interactions.length > 0 && (
            <span className="text-[9px] bg-slate-900 text-slate-300 rounded-full px-1.5">{interactions.length}</span>
          )}
        </div>
        <div className="flex items-center gap-2">
          {expanded && interactions.length > 0 && (
            <button onClick={(e) => { e.stopPropagation(); onClear?.() }} title="Clear traces"
              className="text-slate-500 hover:text-slate-300 transition-colors">
              <svg className="w-3.5 h-3.5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M19 7l-.867 12.142A2 2 0 0116.138 21H7.862a2 2 0 01-1.995-1.858L5 7m5 4v6m4-6v6m1-10V4a1 1 0 00-1-1h-4a1 1 0 00-1 1v3M4 7h16" />
              </svg>
            </button>
          )}
          <svg className={`w-3.5 h-3.5 text-slate-400 transition-transform ${expanded ? 'rotate-180' : ''}`} fill="none" stroke="currentColor" viewBox="0 0 24 24">
            <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M5 15l7-7 7 7" />
          </svg>
        </div>
      </button>
      {expanded && (
        <div className="h-[calc(100%-2rem)] overflow-y-auto px-3 py-2 space-y-1.5">
          {reversed.length === 0 ? (
            <div className="text-xs text-slate-400 text-center py-4">No trace events yet. Send a message to start.</div>
          ) : (
            reversed.map((interaction, i) => (
              <InteractionGroup key={i} interaction={interaction} defaultExpanded={i === 0} />
            ))
          )}
        </div>
      )}
    </div>
  )
}
