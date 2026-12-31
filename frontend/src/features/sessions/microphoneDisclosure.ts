// Kept per person on this device: what the microphone does is said once, before its first use (FR-076).
const keyOf = (userId: string) => `halaqaty_microphone_disclosure_${userId}`

export const microphoneDisclosure = {
  isAgreed: (userId: string) => localStorage.getItem(keyOf(userId)) === 'agreed',
  agree: (userId: string) => localStorage.setItem(keyOf(userId), 'agreed'),
  forget: (userId: string) => localStorage.removeItem(keyOf(userId)),
}
