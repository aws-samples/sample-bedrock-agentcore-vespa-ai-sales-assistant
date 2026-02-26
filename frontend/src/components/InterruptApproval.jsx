import { useState } from 'react'

export default function InterruptApproval({ interrupt, onApprove, onReject, responseType: parentResponseType }) {
  const [isProcessing, setIsProcessing] = useState(false)
  const [localResponseType, setLocalResponseType] = useState(null)
  const responseType = parentResponseType || localResponseType

  const handleApprove = async () => {
    if (responseType) return
    setIsProcessing(true)
    setLocalResponseType('approved')
    await onApprove(interrupt.interrupt_id)
  }

  const handleReject = async () => {
    if (responseType) return
    setIsProcessing(true)
    setLocalResponseType('rejected')
    await onReject(interrupt.interrupt_id)
  }

  const message = interrupt.reason?.message || 'Approval required'

  return (
    <div className="my-3 bg-amber-50 border-2 border-amber-400 rounded-lg p-4 shadow-sm">
      <div className="flex items-start gap-4">
        <div className="text-2xl">⚠️</div>
        <div className="flex-1">
          <p className="text-amber-900 font-medium mb-3">{message}</p>
          {responseType ? (
            <div className={`px-4 py-2.5 rounded-lg font-medium text-sm inline-flex items-center gap-2 ${
              responseType === 'approved'
                ? 'bg-green-100 text-green-800 border border-green-300'
                : 'bg-red-100 text-red-800 border border-red-300'
            }`}>
              <span>{responseType === 'approved' ? '✓ Approved' : '✕ Rejected'}</span>
            </div>
          ) : (
            <div className="flex gap-3">
              <button onClick={handleApprove} disabled={isProcessing}
                className="px-6 py-2.5 rounded-lg font-medium text-sm bg-green-600 text-white hover:bg-green-700 disabled:bg-gray-400 transition-colors">
                {isProcessing ? 'Processing...' : 'Approve'}
              </button>
              <button onClick={handleReject} disabled={isProcessing}
                className="px-6 py-2.5 rounded-lg font-medium text-sm bg-red-600 text-white hover:bg-red-700 disabled:bg-gray-400 transition-colors">
                {isProcessing ? 'Processing...' : 'Reject'}
              </button>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
