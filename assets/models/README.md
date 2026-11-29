# Face recognition model

`mobilefacenet.tflite` — MobileFaceNet face-embedding model (float32).

| | |
|---|---|
| Source file | https://github.com/syaringan357/Android-MobileFaceNet-MTCNN-FaceAntiSpoofing/blob/master/app/src/main/assets/MobileFaceNet.tflite (renamed) |
| Source repo licence | MIT (repo `LICENSE`, reproduced below) |
| Upstream model | Converted from https://github.com/sirius-ai/MobileFaceNet_TF (Apache-2.0), as stated in the source repo's README |
| Input | `[2, 112, 112, 3]` float32, NHWC RGB, `(v - 127.5) / 128` |
| Output | `[2, 192]` float32 embeddings (L2-normalised in the app) |
| Size | 5,233,396 bytes |
| sha256 | `d8ba40c0127fb8ca9917e8fddc79bbbda063657bc92a496d34da0bc8a760443b` |

The model has a fixed batch of 2 (it was exported to compare two faces in one
call). `TfliteFaceMatcher` reads the shapes from the interpreter at load time,
fills every batch slot with the same face and uses the first output row.
Embeddings are stored with `embeddingModel = "mobilefacenet-v1"`; replacing
this file with a different model requires a new model id.

## Licence (source repo)

```
MIT License

Copyright (c) 2019 syaringan357

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

Upstream MobileFaceNet_TF is Apache-2.0
(https://github.com/sirius-ai/MobileFaceNet_TF/blob/master/LICENSE).

## Training-data caveat

The model weights were trained on public face datasets whose own licences may
restrict commercial use. The MIT/Apache-2.0 licences above cover the code and
the model file, not necessarily the training data. Review this before any
commercial deployment.
