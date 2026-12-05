// Copyright lowRISC contributors (OpenTitan project).
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

use anyhow::Result;
use cryptoki::mechanism::Mechanism;
use cryptoki::object::Attribute;
use cryptoki::session::Session;
use serde::{Deserialize, Serialize};
use std::any::Any;
use std::path::{Path, PathBuf};

use crate::commands::{update_path_if_relative, BasicResult, Dispatch};
use crate::error::HsmError;
use crate::module::Module;
use crate::util::attribute::KeyType;
use crate::util::helper;

#[derive(clap::Args, Debug, Serialize, Deserialize)]
pub struct Decrypt {
    #[arg(long)]
    id: Option<String>,
    #[arg(short, long)]
    label: Option<String>,
    #[arg(short, long)]
    output: Option<PathBuf>,
    input: PathBuf,
}

#[typetag::serde(name = "rsa-decrypt")]
impl Dispatch for Decrypt {
    fn run(
        &self,
        _context: &dyn Any,
        _hsm: &Module,
        session: Option<&Session>,
    ) -> Result<Box<dyn erased_serde::Serialize>> {
        let session = session.ok_or(HsmError::SessionRequired)?;
        let mut attrs = helper::search_spec(self.id.as_deref(), self.label.as_deref())?;
        attrs.push(Attribute::KeyType(KeyType::Rsa.try_into()?));
        attrs.push(Attribute::Decrypt(true));
        let object = helper::find_one_object(session, &attrs)?;

        let data = std::fs::read(&self.input)?;
        let result = session.decrypt(&Mechanism::RsaPkcs, object, &data)?;
        if let Some(output) = &self.output {
            std::fs::write(output, &result)?;
        }
        Ok(Box::<BasicResult>::default())
    }

    fn update_paths(&mut self, json_path: &Path) {
        update_path_if_relative(&mut self.input, json_path);

        if let Some(output) = &mut self.output {
            update_path_if_relative(output, json_path);
        }
    }
}
