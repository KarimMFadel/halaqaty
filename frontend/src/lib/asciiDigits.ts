/** Arabic and Persian keyboards type their own digits; the app stores and shows 0 to 9. */
export const asciiDigits = (text: string) => text.replace(/[٠-٩۰-۹]/g, (digit) => String(digit.charCodeAt(0) & 0xf))
