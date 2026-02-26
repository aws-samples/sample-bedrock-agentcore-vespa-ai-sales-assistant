import { useState, useEffect, useRef } from 'react'
import ChatMessage from './components/ChatMessage'
import ChatInput from './components/ChatInput'
import TracePanel from './components/TracePanel'
import useAuth from './hooks/useAuth'
import useStreaming from './hooks/useStreaming'

const LOCAL_BACKEND_URL = import.meta.env.VITE_LOCAL_BACKEND_URL
const DEPLOYED_BACKEND_URL = import.meta.env.VITE_DEPLOYED_BACKEND_URL
const BACKEND_URL = DEPLOYED_BACKEND_URL || LOCAL_BACKEND_URL || ''

export default function App() {
  const { token, accessToken, loading, logout, isAuthenticated, getValidAccessToken } = useAuth()
  const { streamMessage, respondToInterrupt, isStreaming } = useStreaming()

  const [messages, setMessages] = useState([])
  const [currentMessage, setCurrentMessage] = useState(null)
  const [sessionId, setSessionId] = useState(() => crypto.randomUUID())
  const [pendingInterrupt, setPendingInterrupt] = useState(null)
  const [respondedInterrupts, setRespondedInterrupts] = useState(new Map())
  const [traces, setTraces] = useState([])

  const ts = () => new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' })
  const addTrace = (entry) => setTraces(prev => [...prev, { ...entry, time: ts() }])

  const handleNewSession = () => {
    setMessages([])
    setCurrentMessage(null)
    setSessionId(crypto.randomUUID())
    setPendingInterrupt(null)
    setRespondedInterrupts(new Map())
    setTraces([])
  }

  const messagesEndRef = useRef(null)
  const chatContainerRef = useRef(null)

  useEffect(() => {
    const { scrollTop, scrollHeight, clientHeight } = chatContainerRef.current || {}
    if (!chatContainerRef.current || scrollHeight - scrollTop - clientHeight < 100) {
      messagesEndRef.current?.scrollIntoView({ behavior: 'smooth' })
    }
  }, [messages, currentMessage])

  const handleSend = async (message) => {
    addTrace({ type: 'user', label: `User: ${message.slice(0, 60)}${message.length > 60 ? '...' : ''}`, detail: message })
    setMessages(prev => [...prev, { role: 'user', content: message, timestamp: new Date().toISOString() }])

    const assistantMessage = { role: 'assistant', content: '', contentBlocks: [], timestamp: new Date().toISOString() }
    setCurrentMessage(assistantMessage)

    const orderedBlocks = []
    let currentTextBuffer = ''
    let currentSubTextBlock = null

    try {
      await streamMessage(BACKEND_URL, message, accessToken, sessionId, (event) => {
        if (event.type === 'text') {
          currentSubTextBlock = null
          currentTextBuffer += event.content
          const lastBlock = orderedBlocks[orderedBlocks.length - 1]
          if (lastBlock?.type === 'text') lastBlock.content = currentTextBuffer
          else orderedBlocks.push({ type: 'text', content: currentTextBuffer })
          setCurrentMessage(prev => ({ ...prev, contentBlocks: [...orderedBlocks] }))
        } else if (event.type === 'tool_start') {
          currentTextBuffer = ''
          addTrace({ type: 'tool_start', label: `Tool call: ${event.name}`, detail: { toolUseId: event.toolUseId, name: event.name } })
        } else if (event.type === 'tool') {
          orderedBlocks.push({ type: 'tool', toolBlock: { ...event, isSubAgent: false } })
          setCurrentMessage(prev => ({ ...prev, contentBlocks: [...orderedBlocks] }))
          addTrace({ type: 'tool', label: `Tool: ${event.name} (${Object.keys(event.input || {}).length} args)`, detail: { name: event.name, input: event.input } })
        } else if (event.type === 'tool_result') {
          addTrace({ type: 'tool_result', label: `Result: ${event.status} (${(event.content || '').length} chars)`, detail: event.content })
        } else if (event.type === 'sub_text') {
          if (!currentSubTextBlock) currentSubTextBlock = { type: 'sub_text', content: '' }
          currentSubTextBlock.content += event.content
        } else if (event.type === 'sub_tool') {
          if (currentSubTextBlock?.content) { orderedBlocks.push({ ...currentSubTextBlock }); currentSubTextBlock = null }
          orderedBlocks.push({ type: 'tool', toolBlock: { ...event, toolUseId: event.toolUseId || `sub-${Date.now()}`, isSubAgent: true } })
          setCurrentMessage(prev => ({ ...prev, contentBlocks: [...orderedBlocks] }))
        } else if (event.type === 'interrupt') {
          setPendingInterrupt(event)
          orderedBlocks.push({ type: 'interrupt', interrupt: event })
          setCurrentMessage(prev => ({ ...prev, contentBlocks: [...orderedBlocks] }))
          addTrace({ type: 'tool', label: `Interrupt: ${event.name}`, detail: event })
        } else if (event.type === 'result') {
          currentSubTextBlock = null
          setMessages(prev => [...prev, { ...assistantMessage, contentBlocks: [...orderedBlocks], content: currentTextBuffer }])
          setCurrentMessage(null)
          addTrace({ type: 'result', label: 'Response complete', detail: currentTextBuffer })
        }
      }, getValidAccessToken)
    } catch (err) {
      setMessages(prev => [...prev, { role: 'assistant', content: `Error: ${err.message}`, timestamp: new Date().toISOString() }])
      setCurrentMessage(null)
      addTrace({ type: 'error', label: `Error: ${err.message}`, detail: err.message })
    }
  }

  const handleInterruptResponse = async (interruptId, type) => {
    setRespondedInterrupts(prev => new Map(prev).set(interruptId, type))
    addTrace({ type: 'user', label: `Interrupt response: ${type}` })
    let textBuffer = ''
    try {
      await respondToInterrupt(BACKEND_URL, interruptId, type === 'approved' ? 'approve' : 'reject', accessToken, sessionId, (event) => {
        if (event.type === 'text') {
          textBuffer += event.content
          setCurrentMessage(prev => {
            const blocks = [...(prev?.contentBlocks || [])]
            const last = blocks[blocks.length - 1]
            if (last?.type === 'text') blocks[blocks.length - 1] = { ...last, content: textBuffer }
            else blocks.push({ type: 'text', content: textBuffer })
            return { ...prev, contentBlocks: blocks }
          })
        } else if (event.type === 'result') {
          setCurrentMessage(prev => { if (prev) setMessages(msgs => [...msgs, prev]); return null })
          setPendingInterrupt(null)
        }
      }, getValidAccessToken)
    } catch { setPendingInterrupt(null) }
  }

  if (loading) return (
    <div className="flex items-center justify-center min-h-screen bg-gradient-to-br from-gray-50 to-gray-100">
      <p className="text-gray-600">Loading...</p>
    </div>
  )

  if (!isAuthenticated) return (
    <div className="flex items-center justify-center min-h-screen bg-gradient-to-br from-gray-50 to-gray-100">
      <p className="text-gray-600">Redirecting to login...</p>
    </div>
  )

  return (
    <div className="flex flex-col h-screen bg-gradient-to-br from-gray-50 to-gray-100">
      <div className="bg-white border-b border-gray-200 shadow-sm flex-shrink-0">
        <div className="max-w-5xl mx-auto px-6 py-4 flex items-center justify-between">
          <div>
            <h1 className="text-xl font-bold text-gray-900">🛍️ Vespa Sales Assistant</h1>
            <p className="text-sm text-gray-600">Product search powered by Vespa AI + Amazon Bedrock</p>
          </div>
          <div className="flex items-center gap-4">
            <button
              onClick={handleNewSession}
              disabled={isStreaming}
              className="px-4 py-2 text-sm bg-blue-100 text-blue-700 rounded-md hover:bg-blue-200 disabled:opacity-50 transition-colors"
            >
              + New Session
            </button>
            <button onClick={logout} className="px-4 py-2 text-sm text-gray-700 hover:text-gray-900">Logout</button>
          </div>
        </div>
      </div>

      <div ref={chatContainerRef} className="flex-1 overflow-y-auto">
        <div className="max-w-5xl mx-auto px-6 py-6 space-y-4">
          {messages.length === 0 && !currentMessage && (
            <div className="text-center py-12">
              <div className="text-6xl mb-4">🛍️</div>
              <h2 className="text-2xl font-semibold text-gray-900 mb-2">Vespa Sales Assistant</h2>
              <p className="text-gray-600 mb-6">Search products, compare prices, or ask anything</p>
              <div className="flex flex-wrap justify-center gap-2">
                {['Show me screwdrivers under $30', 'What are the latest trends in smart home devices?', 'Compare top-rated pet toys with online reviews'].map(q => (
                  <button key={q} onClick={() => handleSend(q)}
                    className="px-4 py-2 text-sm bg-white border border-gray-200 rounded-full hover:bg-blue-50 hover:border-blue-300 transition-colors text-gray-700">
                    {q}
                  </button>
                ))}
              </div>
            </div>
          )}
          {messages.map((msg, i) => (
            <ChatMessage key={i} message={msg} isStreaming={false}
              onApprove={(id) => handleInterruptResponse(id, 'approved')}
              onReject={(id) => handleInterruptResponse(id, 'rejected')}
              respondedInterrupts={respondedInterrupts} />
          ))}
          {currentMessage && (
            <ChatMessage message={currentMessage} isStreaming={isStreaming}
              onApprove={(id) => handleInterruptResponse(id, 'approved')}
              onReject={(id) => handleInterruptResponse(id, 'rejected')}
              respondedInterrupts={respondedInterrupts} />
          )}
          {isStreaming && currentMessage && (!currentMessage.contentBlocks || currentMessage.contentBlocks.length === 0) && (
            <div className="flex items-center gap-2 px-3 py-2 text-xs text-gray-500">
              <div className="flex gap-1">
                <div className="w-1.5 h-1.5 rounded-full bg-blue-500 animate-bounce" style={{ animationDelay: '0ms' }} />
                <div className="w-1.5 h-1.5 rounded-full bg-blue-500 animate-bounce" style={{ animationDelay: '150ms' }} />
                <div className="w-1.5 h-1.5 rounded-full bg-blue-500 animate-bounce" style={{ animationDelay: '300ms' }} />
              </div>
              <span>Agent is thinking...</span>
            </div>
          )}
          <div ref={messagesEndRef} />
        </div>
      </div>

      <div className="flex-shrink-0 bg-white border-t border-gray-200 shadow-lg">
        <div className="max-w-5xl mx-auto">
          <ChatInput onSend={handleSend} disabled={isStreaming || pendingInterrupt !== null} />
        </div>
      </div>

      <TracePanel traces={traces} onClear={() => setTraces([])} />
    </div>
  )
}
