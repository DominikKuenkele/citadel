use serde::Deserialize;
use std::io::Read;

pub struct Citadel {
    pub server: String,
    pub token: String,
}

#[derive(Deserialize)]
pub struct Changes {
    pub revision: i64,
    pub papers: Vec<SyncedPaper>,
    pub removed: Vec<i64>,
}

#[derive(Deserialize)]
pub struct SyncedPaper {
    pub paper: Paper,
    pub pdf: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Paper {
    pub paper_id: i64,
}

pub struct Pdf {
    pub bytes: Vec<u8>,
    pub name: String,
}

impl Citadel {
    fn url(&self, path: &str) -> String {
        format!("{}{path}", self.server.trim_end_matches('/'))
    }

    fn auth(&self) -> String {
        format!("Bearer {}", self.token)
    }

    pub fn changes(&self, since: i64) -> Result<Changes, ureq::Error> {
        ureq::get(self.url(&format!("/api/sync?since={since}")))
            .header("Authorization", self.auth())
            .call()?
            .body_mut()
            .read_json()
    }

    pub fn original_pdf(&self, paper_id: i64) -> Result<Pdf, ureq::Error> {
        let mut response = ureq::get(self.url(&format!("/api/papers/{paper_id}/pdf/original")))
            .header("Authorization", self.auth())
            .call()?;
        let name = response
            .headers()
            .get("Content-Disposition")
            .and_then(|v| v.to_str().ok())
            .and_then(file_name)
            .unwrap_or_else(|| format!("Paper {paper_id}"));
        let mut bytes = Vec::new();
        response
            .body_mut()
            .with_config()
            .limit(100 * 1024 * 1024)
            .reader()
            .read_to_end(&mut bytes)?;
        Ok(Pdf { bytes, name })
    }

    pub fn upload(
        &self,
        paper_id: i64,
        pdf_sha256: &str,
        bundle: Vec<u8>,
    ) -> Result<String, ureq::Error> {
        ureq::put(self.url(&format!(
            "/api/papers/{paper_id}/remarkable?pdf={pdf_sha256}"
        )))
        .header("Authorization", self.auth())
        .header("Content-Type", "application/octet-stream")
        .send(&bundle[..])?
        .body_mut()
        .read_to_string()
    }
}

/// From `filename*=UTF-8''…`, as only it carries the name whole.
pub fn file_name(disposition: &str) -> Option<String> {
    let encoded = disposition
        .split(';')
        .map(str::trim)
        .find_map(|p| p.strip_prefix("filename*=UTF-8''"))?;
    let mut bytes = Vec::new();
    let mut rest = encoded.as_bytes();
    while let Some((&b, tail)) = rest.split_first() {
        if b == b'%' && tail.len() >= 2 {
            bytes.push(u8::from_str_radix(std::str::from_utf8(&tail[..2]).ok()?, 16).ok()?);
            rest = &tail[2..];
        } else {
            bytes.push(b);
            rest = tail;
        }
    }
    let name = String::from_utf8(bytes).ok()?;
    Some(name.strip_suffix(".pdf").unwrap_or(&name).to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_the_whole_name_from_the_encoded_file_name() {
        let header = "inline; filename=\"k_nkele-2026 - _ber S_tze.pdf\"; filename*=UTF-8''k%C3%BCnkele-2026%20-%20%C3%9Cber%20S%C3%A4tze.pdf";
        assert_eq!(
            file_name(header).as_deref(),
            Some("künkele-2026 - Über Sätze")
        );
    }
}
