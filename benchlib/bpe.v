module benchlib

// Deterministic byte-level BPE merges ordered by merge rank (0..N-1).
// Every merge pair combines tokens reachable from single UTF-8 bytes or earlier merges,
// guaranteeing 100% lossless byte-preserving invertibility (encoded.join('') == input).
const bpe_merge_pairs = [
	// Whitespace, newlines, ANSI prefixes, and common punctuation delimiters
	['\r', '\n'],
	[' ', ' '],
	['  ', '  '],
	['\x1b', '['],
	['\x1b[', '0'],
	['\x1b[0', 'm'],
	['\x1b[', '1'],
	['\x1b[1', 'm'],
	['\x1b[', '2'],
	['\x1b[', '3'],
	['\x1b[3', '1'],
	['\x1b[3', '2'],
	['\x1b[3', '3'],
	['\x1b[3', '6'],
	['\x1b[2', 'K'],
	['\x1b[2', 'J'],
	['-', '-'],
	['=', '='],
	[':', ':'],
	['/', '/'],
	['.', '.'],
	['-', '>'],
	['=', '>'],
	['@', '@'],
	['~', '~'],
	['|', '|'],
	['[', ']'],
	['(', ')'],
	['{', '}'],
	// Digit bigrams / trigrams (paired with cl100k-style 1..3 digit pre-tokenization)
	['0', '0'],
	['00', '0'],
	['1', '0'],
	['1', '00'],
	['10', '0'],
	['2', '0'],
	['20', '0'],
	['5', '0'],
	// High-priority subword pairs (ordered so 'line' and 'test' merge cleanly before 'in'/'es')
	['l', 'i'],
	['n', 'e'],
	['li', 'ne'],
	['t', 'e'],
	['s', 't'],
	['te', 'st'],
	// Common ASCII bigrams
	['e', 'r'],
	['i', 'n'],
	['t', 'h'],
	['r', 'e'],
	['o', 'n'],
	['a', 'n'],
	['e', 'n'],
	['a', 't'],
	['t', 'i'],
	['e', 's'],
	['o', 'r'],
	['a', 'r'],
	['a', 'l'],
	['l', 'e'],
	['e', 'd'],
	['n', 'd'],
	['t', 'o'],
	['n', 't'],
	['i', 's'],
	['i', 't'],
	['e', 't'],
	['s', 'e'],
	['c', 'o'],
	['d', 'e'],
	['r', 'o'],
	['p', 'r'],
	['m', 'e'],
	['a', 's'],
	['o', 'u'],
	['c', 'h'],
	['u', 't'],
	['u', 'n'],
	['a', 'i'],
	['i', 'l'],
	['s', 's'],
	['p', 'a'],
	['f', 'a'],
	['w', 'a'],
	['r', 'n'],
	['l', 'o'],
	['o', 'g'],
	['s', 'r'],
	['d', 'i'],
	['f', 'f'],
	['g', 'i'],
	['b', 'u'],
	['l', 'd'],
	['c', 'm'],
	['f', 'n'],
	['p', 'u'],
	['m', 'u'],
	['t', 'y'],
	['p', 'e'],
	['j', 's'],
	['v', 'e'],
	['c', 'k'],
	['t', 'r'],
	['s', 'y'],
	['h', 't'],
	['t', 'p'],
	['d', 'b'],
	// Common subwords & English/code/CLI fragments built from above pairs
	['in', 'g'],
	['ti', 'on'],
	['me', 'nt'],
	['th', 'e'],
	['an', 'd'],
	['er', 'r'],
	['err', 'or'],
	['wa', 'rn'],
	['warn', 'in'],
	['warnin', 'g'],
	['pa', 'ss'],
	['fa', 'il'],
	['sr', 'c'],
	['di', 'ff'],
	['gi', 't'],
	['bu', 'il'],
	['buil', 'd'],
	['co', 'mp'],
	['comp', 'il'],
	['compil', 'in'],
	['compilin', 'g'],
	['lo', 'g'],
	['ht', 'tp'],
	['js', 'on'],
	['ty', 'pe'],
	['de', 'bu'],
	['debu', 'g'],
	['in', 'fo'],
	['st', 'at'],
	['stat', 'us'],
	['re', 'tu'],
	['retu', 'rn'],
	['mu', 't'],
	['pu', 'b'],
	[' ', 'the'],
	[' ', 'and'],
	[' ', 'error'],
	[' ', 'line'],
	[' ', 'src'],
	[' ', 'test'],
	[' ', 'in'],
	[' ', 'to'],
	[' ', 'for'],
	[' ', 'is'],
	[' ', 't'],
	[' ', 'a'],
	[' ', 'i'],
	[' ', 'o'],
	[' ', 's'],
	[' ', 'c'],
	[' ', 'e'],
	[' ', 'f'],
	[' ', 'p'],
	[' ', 'w'],
	[' ', 'l'],
	[' ', 'd'],
	// Uppercase / log keywords (single-byte expansions)
	['E', 'R'],
	['ER', 'R'],
	['ERR', 'OR'],
	['P', 'A'],
	['PA', 'S'],
	['PAS', 'S'],
	['F', 'A'],
	['FA', 'I'],
	['FAI', 'L'],
	['I', 'N'],
	['IN', 'F'],
	['INF', 'O'],
	['D', 'E'],
	['DE', 'B'],
	['DEB', 'U'],
	['DEBU', 'G'],
	['W', 'A'],
	['WA', 'R'],
	['WAR', 'N'],
]

fn build_bpe_rank_table() map[string]int {
	mut ranks := map[string]int{}
	mut idx := 0
	for pair in bpe_merge_pairs {
		if pair.len != 2 || pair[1] == '' {
			continue
		}
		key := '${pair[0]}\x00${pair[1]}'
		if key !in ranks {
			ranks[key] = idx
			idx++
		}
	}
	return ranks
}

const bpe_ranks_cached = build_bpe_rank_table()

@[inline]
fn is_ascii_letter(b u8) bool {
	return (b >= `a` && b <= `z`) || (b >= `A` && b <= `Z`) || b == `_`
}

@[inline]
fn is_ascii_digit(b u8) bool {
	return b >= `0` && b <= `9`
}

@[inline]
fn is_ascii_ws(b u8) bool {
	return b == ` ` || b == `\t` || b == `\r` || b == `\n`
}

// pretokenize_bpe_chunks applies cl100k_base-style pre-tokenization boundaries:
// contractions, optional-leading-space word runs, 1..3 digit runs, CRLF/whitespace runs,
// and symbol/UTF-8 runs. Concatenating all returned chunks equals text byte-for-byte.
pub fn pretokenize_bpe_chunks(text string) []string {
	if text.len == 0 {
		return []string{}
	}
	bytes := text.bytes()
	n := bytes.len
	mut chunks := []string{}
	mut i := 0
	for i < n {
		b := bytes[i]

		// Contraction suffixes like 's, 't, 're, 've, 'm, 'll, 'd
		if b == `'` && i + 1 < n {
			next := bytes[i + 1]
			if next in [`s`, `t`, `m`, `d`, `S`, `T`, `M`, `D`] {
				chunks << bytes[i..i + 2].bytestr()
				i += 2
				continue
			}
			if i + 2 < n {
				sub := bytes[i + 1..i + 3].bytestr().to_lower()
				if sub in ['re', 've', 'll'] {
					chunks << bytes[i..i + 3].bytestr()
					i += 3
					continue
				}
			}
		}

		// Optional single leading space attached to letters (cl100k pattern: [^\r\n\p{L}\p{N}]?\p{L}+)
		if b == ` ` && i + 1 < n && is_ascii_letter(bytes[i + 1]) {
			mut end := i + 2
			for end < n && is_ascii_letter(bytes[end]) {
				end++
			}
			chunks << bytes[i..end].bytestr()
			i = end
			continue
		}

		// Letter run (plus UTF-8 continuation/non-ASCII word bytes grouped safely)
		if is_ascii_letter(b) {
			mut end := i + 1
			for end < n && is_ascii_letter(bytes[end]) {
				end++
			}
			chunks << bytes[i..end].bytestr()
			i = end
			continue
		}

		// cl100k 1..3 digit grouping
		if is_ascii_digit(b) {
			mut end := i + 1
			for end < n && (end - i) < 3 && is_ascii_digit(bytes[end]) {
				end++
			}
			chunks << bytes[i..end].bytestr()
			i = end
			continue
		}

		// CRLF or newline runs
		if b == `\r` || b == `\n` {
			mut end := i + 1
			for end < n && (bytes[end] == `\r` || bytes[end] == `\n`) {
				end++
			}
			chunks << bytes[i..end].bytestr()
			i = end
			continue
		}

		// Horizontal whitespace runs (spaces / tabs)
		if b == ` ` || b == `\t` {
			mut end := i + 1
			for end < n && (bytes[end] == ` ` || bytes[end] == `\t`) &&
				!(bytes[end] == ` ` && end + 1 < n && is_ascii_letter(bytes[end + 1])) {
				end++
			}
			chunks << bytes[i..end].bytestr()
			i = end
			continue
		}

		// ANSI CSI escape prefix grouped cleanly if present
		if b == `\x1b` && i + 1 < n && bytes[i + 1] == `[` {
			mut end := i + 2
			for end < n && bytes[end] >= 0x20 && bytes[end] <= 0x3f {
				end++
			}
			if end < n && bytes[end] >= 0x40 && bytes[end] <= 0x7e {
				end++
			}
			chunks << bytes[i..end].bytestr()
			i = end
			continue
		}

		// Punctuation / non-ASCII UTF-8 bytes
		if b >= 0x80 {
			mut end := i + 1
			for end < n && bytes[end] >= 0x80 {
				end++
			}
			chunks << bytes[i..end].bytestr()
			i = end
			continue
		}

		mut end := i + 1
		for end < n && !is_ascii_letter(bytes[end]) && !is_ascii_digit(bytes[end]) &&
			!is_ascii_ws(bytes[end]) && bytes[end] != `\x1b` && bytes[end] < 0x80 {
			end++
		}
		chunks << bytes[i..end].bytestr()
		i = end
	}
	return chunks
}

fn bpe_encode_chunk(chunk string, ranks &map[string]int) []string {
	if chunk.len == 0 {
		return []string{}
	}
	if chunk.len == 1 {
		return [chunk]
	}
	mut word := []string{cap: chunk.len}
	for b in chunk.bytes() {
		word << [b].bytestr()
	}
	for word.len >= 2 {
		mut best_rank := int(1_000_000_000)
		mut best_left := ''
		mut best_right := ''
		for idx in 0 .. word.len - 1 {
			key := '${word[idx]}\x00${word[idx + 1]}'
			if r := ranks[key] {
				if r < best_rank {
					best_rank = r
					best_left = word[idx]
					best_right = word[idx + 1]
				}
			}
		}
		if best_rank == int(1_000_000_000) {
			break
		}
		mut next_word := []string{cap: word.len}
		mut i := 0
		for i < word.len {
			if i + 1 < word.len && word[i] == best_left && word[i + 1] == best_right {
				next_word << best_left + best_right
				i += 2
			} else {
				next_word << word[i]
				i++
			}
		}
		word = next_word.clone()
	}
	return word
}

// bpe_encode_tokens applies deterministic byte-level BPE encoding over UTF-8 text.
// Rare/unseen byte sequences fall back to single-byte base tokens so encoding is lossless.
pub fn bpe_encode_tokens(text string) []string {
	if text.len == 0 {
		return []string{}
	}
	chunks := pretokenize_bpe_chunks(text)
	mut out := []string{cap: chunks.len * 2}
	for chunk in chunks {
		out << bpe_encode_chunk(chunk, &bpe_ranks_cached)
	}
	return out
}

// count_bpe_tokens returns exact subword token count produced by embedded byte-level BPE.
pub fn count_bpe_tokens(text string) int {
	return bpe_encode_tokens(text).len
}

// count_lexical_text_tokens retains simple regex-free lexical word/punct counting for reference.
pub fn count_lexical_text_tokens(text string) int {
	if text.len == 0 {
		return 0
	}
	mut tokens := 0
	mut in_word := false
	mut in_punct := false
	for b in text.bytes() {
		is_word := (b >= `a` && b <= `z`) || (b >= `A` && b <= `Z`) || (b >= `0` && b <= `9`)
			|| b == `_` || b >= 0x80
		is_ws := b == ` ` || b == `\t` || b == `\r` || b == `\n`
		if is_word {
			if !in_word {
				tokens++
				in_word = true
			}
			in_punct = false
		} else if is_ws {
			in_word = false
			in_punct = false
		} else {
			in_word = false
			if !in_punct {
				tokens++
				in_punct = true
			}
		}
	}
	return tokens
}
