import { useState } from 'react'

export default function ChatInput({ onSend, disabled }) {
  const [input, setInput] = useState('')

  const handleSubmit = (e) => {
    e.preventDefault()
    if (!input.trim() || disabled) return
    onSend(input)
    setInput('')
  }

  return (
    <div className="px-6 py-4">
      <form onSubmit={handleSubmit} className="flex gap-3">
        <input
          type="text"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          onKeyDown={(e) => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); handleSubmit(e) } }}
          disabled={disabled}
          placeholder={disabled ? "Agent is thinking..." : "Ask about products, search the web..."}
          className="flex-1 bg-white text-gray-900 rounded-full px-5 py-3 border border-gray-300
                   focus:outline-none focus:border-blue-500 focus:ring-2 focus:ring-blue-200
                   disabled:opacity-50 disabled:cursor-not-allowed placeholder-gray-400 transition-all"
        />
        <button
          type="submit"
          disabled={disabled || !input.trim()}
          className="bg-gradient-to-r from-blue-600 to-blue-500 hover:from-blue-700 hover:to-blue-600
                   text-white px-8 py-3 rounded-full font-medium shadow-md hover:shadow-lg
                   disabled:opacity-50 disabled:cursor-not-allowed transition-all duration-200"
        >
          {disabled ? 'Thinking...' : 'Send'}
        </button>
      </form>
    </div>
  )
}
