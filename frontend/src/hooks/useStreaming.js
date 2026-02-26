import { useState } from 'react'

export default function useStreaming() {
  const [isStreaming, setIsStreaming] = useState(false)

  const streamRequest = async (endpoint, body, headers, onEvent) => {
    let response = await fetch(endpoint, { method: 'POST', headers, body: JSON.stringify(body) })

    if (!response.ok) throw new Error(`HTTP error! status: ${response.status}`)

    const reader = response.body.getReader()
    const decoder = new TextDecoder()
    let buffer = ''

    while (true) {
      const { done, value } = await reader.read()
      if (done) break

      buffer += decoder.decode(value, { stream: true })
      const lines = buffer.split('\n')
      buffer = lines.pop() || ''

      for (const line of lines) {
        if (!line.trim()) continue
        try { onEvent(JSON.parse(line)) }
        catch (err) { console.error('Failed to parse event:', line, err) }
      }
    }
  }

  const streamMessage = async (endpoint, message, accessToken, sessionId, onEvent, getValidAccessToken) => {
    setIsStreaming(true)
    try {
      const validToken = getValidAccessToken ? await getValidAccessToken() : accessToken
      await streamRequest(
        endpoint,
        { prompt: message },
        {
          'Content-Type': 'application/json',
          'Authorization': `Bearer ${validToken}`,
          'X-Amzn-Bedrock-AgentCore-Runtime-Session-Id': sessionId
        },
        onEvent
      )
      setIsStreaming(false)
    } catch (error) {
      setIsStreaming(false)
      throw error
    }
  }

  const respondToInterrupt = async (endpoint, interruptId, response, accessToken, sessionId, onEvent, getValidAccessToken) => {
    setIsStreaming(true)
    try {
      const validToken = getValidAccessToken ? await getValidAccessToken() : accessToken
      await streamRequest(
        endpoint,
        { prompt: response },
        {
          'Content-Type': 'application/json',
          'Authorization': `Bearer ${validToken}`,
          'X-Amzn-Bedrock-AgentCore-Runtime-Session-Id': sessionId,
          'X-Amzn-Bedrock-AgentCore-Runtime-Custom-Interrupt-Id': interruptId
        },
        onEvent
      )
      setIsStreaming(false)
    } catch (error) {
      setIsStreaming(false)
      throw error
    }
  }

  return { streamMessage, respondToInterrupt, isStreaming }
}
