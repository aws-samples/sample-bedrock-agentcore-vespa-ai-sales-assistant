import { useState, useEffect } from 'react'
import { jwtDecode } from 'jwt-decode'

const COGNITO_DOMAIN = import.meta.env.VITE_COGNITO_DOMAIN
const CLIENT_ID = import.meta.env.VITE_CLIENT_ID
const AWS_REGION = import.meta.env.VITE_AWS_REGION
const CALLBACK_URL = `${window.location.origin}/callback`
const LOGOUT_URL = window.location.origin

export default function useAuth() {
  const [token, setToken] = useState(null)
  const [accessToken, setAccessToken] = useState(null)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(null)

  const isTokenExpired = (token) => {
    try {
      const decoded = jwtDecode(token)
      return decoded.exp * 1000 < Date.now() + 30000
    } catch { return true }
  }

  const getUserId = () => {
    try {
      const storedToken = localStorage.getItem('id_token')
      if (!storedToken) return null
      return jwtDecode(storedToken).sub
    } catch { return null }
  }

  const refreshToken = async () => {
    try {
      const storedRefreshToken = localStorage.getItem('refresh_token')
      if (!storedRefreshToken) throw new Error('No refresh token')

      const response = await fetch(
        `https://${COGNITO_DOMAIN}.auth.${AWS_REGION}.amazoncognito.com/oauth2/token`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
          body: new URLSearchParams({
            grant_type: 'refresh_token', client_id: CLIENT_ID, refresh_token: storedRefreshToken
          })
        }
      )
      if (!response.ok) throw new Error('Token refresh failed')

      const data = await response.json()
      localStorage.setItem('access_token', data.access_token)
      localStorage.setItem('id_token', data.id_token)
      if (data.refresh_token) localStorage.setItem('refresh_token', data.refresh_token)

      setToken(data.id_token)
      setAccessToken(data.access_token)
      return { idToken: data.id_token, accessToken: data.access_token }
    } catch (err) {
      localStorage.removeItem('access_token')
      localStorage.removeItem('refresh_token')
      localStorage.removeItem('id_token')
      redirectToLogin()
      throw err
    }
  }

  const getValidAccessToken = async () => {
    const storedToken = localStorage.getItem('access_token')
    if (!storedToken) { redirectToLogin(); return null }
    if (isTokenExpired(storedToken)) {
      const tokens = await refreshToken()
      return tokens.accessToken
    }
    return storedToken
  }

  useEffect(() => { initAuth() }, [])

  const initAuth = async () => {
    try {
      const code = new URLSearchParams(window.location.search).get('code')
      if (code) { await exchangeCodeForToken(code); return }

      const storedIdToken = localStorage.getItem('id_token')
      const storedAccessToken = localStorage.getItem('access_token')

      if (storedIdToken && storedAccessToken) {
        if (isTokenExpired(storedIdToken)) {
          try { await refreshToken(); setLoading(false); return }
          catch { return }
        }
        setToken(storedIdToken)
        setAccessToken(storedAccessToken)
        setLoading(false)
        return
      }
      redirectToLogin()
    } catch (err) {
      setError(err.message)
      setLoading(false)
    }
  }

  const redirectToLogin = () => {
    window.location.href =
      `https://${COGNITO_DOMAIN}.auth.${AWS_REGION}.amazoncognito.com/oauth2/authorize` +
      `?client_id=${CLIENT_ID}&response_type=code&scope=openid+email+profile&redirect_uri=${encodeURIComponent(CALLBACK_URL)}`
  }

  const exchangeCodeForToken = async (code) => {
    const response = await fetch(
      `https://${COGNITO_DOMAIN}.auth.${AWS_REGION}.amazoncognito.com/oauth2/token`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({
          grant_type: 'authorization_code', client_id: CLIENT_ID, code, redirect_uri: CALLBACK_URL
        })
      }
    )
    if (!response.ok) throw new Error('Token exchange failed')
    const data = await response.json()
    localStorage.setItem('access_token', data.access_token)
    localStorage.setItem('refresh_token', data.refresh_token)
    localStorage.setItem('id_token', data.id_token)
    setToken(data.id_token)
    setAccessToken(data.access_token)
    setLoading(false)
    window.history.replaceState({}, document.title, '/')
  }

  const logout = () => {
    localStorage.removeItem('access_token')
    localStorage.removeItem('refresh_token')
    localStorage.removeItem('id_token')
    window.location.href =
      `https://${COGNITO_DOMAIN}.auth.${AWS_REGION}.amazoncognito.com/logout` +
      `?client_id=${CLIENT_ID}&logout_uri=${encodeURIComponent(LOGOUT_URL)}`
  }

  return { token, accessToken, loading, error, logout, isAuthenticated: !!token, getValidAccessToken, getUserId }
}
